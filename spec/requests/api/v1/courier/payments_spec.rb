require "rails_helper"

RSpec.describe "Courier payment collection", type: :request do
  it "collects a cash payment on delivery" do
    courier = create(:courier, cash_enabled: true, maximum_cash_exposure: 5_000)
    delivery = create(:delivery, courier: courier, status: "at_customer")
    delivery.order.update!(payment_method: "cash")
    Payments::CreatePaymentIntent.call(order: delivery.order)
    headers = auth_headers_for(courier.user, app_type: "courier")

    post "/api/v1/courier/deliveries/#{delivery.id}/collect_cash_payment", headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["payment_intent_status"]).to eq("captured")
  end

  it "denies collecting cash beyond the courier's exposure limit" do
    courier = create(:courier, cash_enabled: true, maximum_cash_exposure: 100)
    delivery = create(:delivery, courier: courier, status: "at_customer")
    delivery.order.update!(payment_method: "cash", total_amount: 1_000)
    Payments::CreatePaymentIntent.call(order: delivery.order)
    headers = auth_headers_for(courier.user, app_type: "courier")

    post "/api/v1/courier/deliveries/#{delivery.id}/collect_cash_payment", headers: headers

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body["error"]["code"]).to eq("cash_exposure_exceeded")
  end

  it "refuses to collect cash before reaching the customer" do
    courier = create(:courier, cash_enabled: true, maximum_cash_exposure: 5_000)
    delivery = create(:delivery, courier: courier, status: "en_route")
    delivery.order.update!(payment_method: "cash")
    Payments::CreatePaymentIntent.call(order: delivery.order)

    post "/api/v1/courier/deliveries/#{delivery.id}/collect_cash_payment",
         headers: auth_headers_for(courier.user, app_type: "courier")

    expect(response.parsed_body["error"]["code"]).to eq("not_at_customer")
    expect(delivery.order.payment_intent.reload).to be_status_created
  end

  describe "giving up on a delivery" do
    let(:courier) { create(:courier) }
    let(:order) { create(:order, current_status: "courier_at_customer") }
    let(:delivery) { create(:delivery, courier: courier, status: "at_customer", order: order) }

    def give_up
      post "/api/v1/courier/deliveries/#{delivery.id}/fail_delivery", params: { failure_reason: "customer_absent" },
           headers: auth_headers_for(courier.user, app_type: "courier"), as: :json
    end

    it "queues one refund for an order that was already paid, even if repeated" do
      create(:payment_intent, order: order, customer: order.customer, status: "captured", payment_method: "mobile_payment")
      2.times { give_up }

      expect(response).to have_http_status(:ok)
      expect(order.reload.current_status).to eq("refund_pending")
      expect(order.refunds.sole).to have_attributes(status: "requested", reason_notes: "customer_absent")
    end

    it "is refused once the cash was collected" do
      create(:payment_intent, order: order, customer: order.customer, status: "captured", payment_method: "cash")
      give_up

      expect(response.parsed_body["error"]["code"]).to eq("cash_already_collected")
      expect(delivery.reload).to be_status_at_customer
    end

    it "just closes an unpaid cash order" do
      create(:payment_intent, order: order, customer: order.customer, status: "created", payment_method: "cash")
      give_up

      expect(order.reload.current_status).to eq("delivery_failed")
      expect(order.refunds).to be_empty
    end
  end

  it "records a POS payment on delivery" do
    courier = create(:courier)
    delivery = create(:delivery, courier: courier)
    delivery.order.update!(payment_method: "pos_on_delivery")
    Payments::CreatePaymentIntent.call(order: delivery.order)
    headers = auth_headers_for(courier.user, app_type: "courier")

    post "/api/v1/courier/deliveries/#{delivery.id}/record_pos_payment", params: { receipt_reference: "RCP-1" },
                                                                          headers: headers, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["payment_intent_status"]).to eq("captured")
  end
end
