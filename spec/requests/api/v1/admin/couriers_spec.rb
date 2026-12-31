require "rails_helper"

RSpec.describe "Admin courier management", type: :request do
  let(:permission) { create(:permission, resource: "organizations", action: "manage") }
  let(:admin_role) { create(:role, code: "platform_admin") }
  let(:admin) { create(:user) }
  let(:admin_headers) { auth_headers_for(admin, app_type: "admin") }

  before do
    create(:role_permission, role: admin_role, permission: permission)
    create(:role_assignment, user: admin, role: admin_role, assigned_by_user: admin)
  end

  it "approves a pending courier" do
    courier = create(:courier)
    expect(courier.approval_status).to eq("pending")

    post "/api/v1/admin/couriers/#{courier.id}/approve", headers: admin_headers

    expect(response.parsed_body["approval_status"]).to eq("approved")
    expect(response.parsed_body["status"]).to eq("active")
  end

  it "rejects a courier with a reason" do
    courier = create(:courier)

    post "/api/v1/admin/couriers/#{courier.id}/reject", params: { reason: "documento vencido" }, headers: admin_headers,
                                                          as: :json

    expect(response.parsed_body["approval_status"]).to eq("rejected")
  end

  it "denies a courier's own token from setting admin-only fields via the admin route" do
    courier_user = create(:user)
    courier = create(:courier, user: courier_user)
    courier_headers = auth_headers_for(courier_user, app_type: "courier")

    patch "/api/v1/admin/couriers/#{courier.id}", params: { cash_enabled: true }, headers: courier_headers, as: :json

    expect(response).to have_http_status(:forbidden)
    expect(courier.reload.cash_enabled).to be(false)
  end

  it "reviews a courier document" do
    document = create(:courier_document)

    post "/api/v1/admin/courier_documents/#{document.id}/approve", headers: admin_headers
    expect(response.parsed_body["status"]).to eq("approved")
  end

  it "force-assigns a courier to a delivery" do
    delivery = create(:delivery, status: "pending_assignment")
    courier = create(:courier, status: "active", approval_status: "approved", cash_enabled: true,
                               maximum_cash_exposure: 5_000)

    post "/api/v1/admin/deliveries/#{delivery.id}/assign", params: { courier_id: courier.id }, headers: admin_headers,
                                                            as: :json

    expect(response.parsed_body["status"]).to eq("assigned")
    expect(response.parsed_body["courier_id"]).to eq(courier.id)
  end

  describe "manual dispatch guards" do
    let(:delivery) do
      create(:delivery, status: "pending_assignment", order: create(:order, current_status: "courier_search"))
    end

    def assign(courier)
      post "/api/v1/admin/deliveries/#{delivery.id}/assign", params: { courier_id: courier.id },
                                                              headers: admin_headers, as: :json
    end

    def ready_courier(**attrs)
      create(:courier, status: "active", approval_status: "approved", cash_enabled: true,
                       maximum_cash_exposure: 1_000_000, **attrs)
    end

    it "hands the delivery to another courier until the food is picked up" do
      first = ready_courier
      second = ready_courier
      advance = lambda do |status, courier|
        Deliveries::TransitionDelivery.call(delivery: delivery.reload, to_status: status, actor_type: "courier",
                                            actor_courier: courier)
      end
      assign(first)
      assign(second)
      expect(response.parsed_body["courier_id"]).to eq(second.id)

      advance.call("accepted", second)
      advance.call("at_merchant", second)
      assign(first)
      expect(delivery.reload).to have_attributes(courier: first, status: "assigned", accepted_at: nil)
      expect(delivery.order.reload.current_status).to eq("courier_search")

      %w[accepted at_merchant picked_up].each { |status| advance.call(status, first) }
      assign(second)
      expect(response).to have_http_status(:conflict)
      expect(delivery.reload.courier).to eq(first)
    end

    it "counts cash held and still to collect against the courier's limit" do
      delivery.order.update!(payment_method: "cash", total_amount: 1_000)
      courier = ready_courier(maximum_cash_exposure: 1_999)
      other = create(:order, payment_method: "cash", total_amount: 1_000, current_status: "en_route")
      create(:payment_intent, order: other, customer: other.customer, status: "created", payment_method: "cash")
      create(:delivery, order: other, courier: courier, status: "en_route")

      assign(courier)
      expect(response.parsed_body["error"]["code"]).to eq("cash_limit_exceeded")

      create(:cash_balance, courier: courier, amount_held: 0, exposure_limit: 2_000)
      assign(courier)
      expect(response).to have_http_status(:ok)
    end

    it "refuses a suspended courier" do
      assign(ready_courier(status: "suspended"))

      expect(response.parsed_body["error"]["code"]).to eq("courier_unavailable")
      expect(delivery.reload.courier).to be_nil
    end

    it "refuses a courier who can't collect cash for a cash order" do
      assign(ready_courier(cash_enabled: false))

      expect(response.parsed_body["error"]["code"]).to eq("cash_not_enabled")
    end
  end

  it "never exposes customer data to merchant staff" do
    order = create(:order)
    staff = create(:user)
    role = create(:role, :organization_scoped, code: "merchant_owner")
    create(:role_permission, role: role, permission: create(:permission, resource: "orders", action: "read"))
    create(:role_assignment, user: staff, role: role, assigned_by_user: staff, organization_id: order.organization_id)
    headers = auth_headers_for(staff, app_type: "merchant")

    %w[orders deliveries mobile_payment_submissions refunds couriers].each do |resource|
      get "/api/v1/admin/#{resource}", headers: headers
      expect(response).to have_http_status(:forbidden), resource
    end
  end
end
