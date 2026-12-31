require "rails_helper"

RSpec.describe "Courier profile and delivery execution", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user, app_type: "courier") }

  it "completes a profile, registers a vehicle and a document" do
    post "/api/v1/courier/profile", params: { courier_type: "baquiano", risk_level: "standard" }, headers: headers,
                                     as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body["approval_status"]).to eq("pending")

    post "/api/v1/courier/vehicles",
         params: { vehicle_type: "motorcycle", brand: "Yamaha", model: "YBR125", plate: "ABC123" },
         headers: headers, as: :json
    expect(response).to have_http_status(:created)

    post "/api/v1/courier/courier_documents",
         params: { document_type: "national_id", attachment_reference: "s3://doc.jpg", document_number: "V-123" },
         headers: headers, as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body["status"]).to eq("pending")
  end

  it "changes availability, going online then offline" do
    create(:courier, user: user)

    post "/api/v1/courier/availabilities", params: { status: "online" }, headers: headers, as: :json
    expect(response.parsed_body["status"]).to eq("online")

    post "/api/v1/courier/availabilities", params: { status: "offline" }, headers: headers, as: :json
    expect(response.parsed_body["status"]).to eq("offline")
  end

  it "records a location ping" do
    create(:courier, user: user)

    post "/api/v1/courier/location_pings",
         params: { latitude: 8.62, longitude: -70.21, source: "gps" }, headers: headers, as: :json
    expect(response).to have_http_status(:created)
  end

  describe "dispatch offers and full delivery execution" do
    it "lets the courier accept an offer and execute the delivery through to PIN-confirmed delivery" do
      courier = create(:courier, user: user, status: "active", approval_status: "approved")
      branch = create(:branch)
      order = create(:order, branch: branch, organization: branch.organization, merchant: branch.merchant,
                              current_status: "courier_search")
      create(:payment_intent, order: order, customer: order.customer, status: "captured")
      delivery = create(:delivery, order: order, branch: branch, status: "offered",
                                    delivery_pin_digest: BlindIndex.digest("4821"))
      offer = create(:dispatch_offer, delivery: delivery, courier: courier)
      create(:dispatch_offer, delivery: delivery, courier: create(:courier)) # a losing competitor

      get "/api/v1/courier/dispatch_offers", headers: headers
      expect(response.parsed_body.map { |o| o["id"] }).to contain_exactly(offer.id)

      post "/api/v1/courier/dispatch_offers/#{offer.id}/accept", headers: headers
      expect(response.parsed_body["status"]).to eq("accepted")
      expect(order.reload.current_status).to eq("courier_assigned")

      post "/api/v1/courier/deliveries/#{delivery.id}/arrive_at_merchant", headers: headers
      expect(response.parsed_body["status"]).to eq("at_merchant")

      post "/api/v1/courier/deliveries/#{delivery.id}/confirm_pickup", headers: headers
      expect(response.parsed_body["status"]).to eq("en_route")
      expect(order.reload.current_status).to eq("en_route")

      post "/api/v1/courier/deliveries/#{delivery.id}/arrive_at_customer", headers: headers
      expect(response.parsed_body["status"]).to eq("at_customer")

      post "/api/v1/courier/deliveries/#{delivery.id}/confirm_delivery", params: { pin: "0000" }, headers: headers,
                                                                          as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]["code"]).to eq("delivery_pin_mismatch")

      post "/api/v1/courier/deliveries/#{delivery.id}/confirm_delivery", params: { pin: "4821" }, headers: headers,
                                                                          as: :json
      expect(response.parsed_body["status"]).to eq("delivered")
      expect(order.reload.current_status).to eq("delivered")
    end

    it "rejects an offer that doesn't belong to this courier" do
      other_offer = create(:dispatch_offer)
      create(:courier, user: user)

      post "/api/v1/courier/dispatch_offers/#{other_offer.id}/accept", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end

  it "lets the courier report a delivery incident" do
    courier = create(:courier, user: user)
    delivery = create(:delivery, status: "at_merchant", courier: courier)

    post "/api/v1/courier/deliveries/#{delivery.id}/delivery_incidents",
         params: { incident_type: "customer_unreachable", description: "No contesta" }, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    expect(DeliveryIncident.count).to eq(1)
  end

  describe "POST /api/v1/courier/deliveries/:id/accept" do
    let(:assigned_courier) { create(:courier, status: "active", approval_status: "approved") }
    let(:manual_delivery) do
      create(:order, current_status: "courier_search").then { |order| create(:delivery, order: order) }
    end

    before do
      Deliveries::TransitionDelivery.call(delivery: manual_delivery, to_status: "assigned", actor_type: "system",
                                          extra_attrs: { courier_id: assigned_courier.id })
    end

    it "lets the courier take a delivery an admin assigned by hand" do
      post "/api/v1/courier/deliveries/#{manual_delivery.id}/accept",
           headers: auth_headers_for(assigned_courier.user, app_type: "courier")

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["status"]).to eq("accepted")
      expect(manual_delivery.order.reload.current_status).to eq("courier_assigned")
    end

    it "shows the customer's contact details only while the delivery is active" do
      headers = auth_headers_for(assigned_courier.user, app_type: "courier")
      fetch = lambda do
        get "/api/v1/courier/deliveries", headers: headers
        response.parsed_body.sole
      end

      expect(fetch.call).to include("customer" => nil, "dropoff_location" => nil)
      expect(fetch.call["order"]).to include("public_number" => manual_delivery.order.public_number,
                                             "payment_captured" => false)

      Deliveries::TransitionDelivery.call(delivery: manual_delivery, to_status: "accepted", actor_type: "system")
      expect(fetch.call["customer"]["phone"]).to start_with("+58")

      Deliveries::TransitionDelivery.call(delivery: manual_delivery, to_status: "failed", actor_type: "system",
                                          failure_reason: "customer_absent")
      expect(fetch.call).to include("customer" => nil, "dropoff_location" => nil)
    end

    it "treats a repeated pickup as already done" do
      headers = auth_headers_for(assigned_courier.user, app_type: "courier")
      %w[accept arrive_at_merchant confirm_pickup confirm_pickup].each do |action|
        post "/api/v1/courier/deliveries/#{manual_delivery.id}/#{action}", headers: headers
        expect(response).to have_http_status(:ok), action
      end
      expect(response.parsed_body["status"]).to eq("en_route")
    end

    it "hides it from any other courier" do
      other = create(:courier, status: "active", approval_status: "approved")
      post "/api/v1/courier/deliveries/#{manual_delivery.id}/accept",
           headers: auth_headers_for(other.user, app_type: "courier")

      expect(response).to have_http_status(:not_found)
      expect(manual_delivery.reload.status).to eq("assigned")
    end
  end
end
