require "rails_helper"

RSpec.describe "Admin merchant registration review", type: :request do
  let(:permission) { create(:permission, resource: "organizations", action: "manage") }
  let(:admin_role) { create(:role, code: "platform_admin") }
  let(:admin) { create(:user) }
  let(:admin_headers) { auth_headers_for(admin, app_type: "admin") }

  before do
    create(:role, code: "merchant_owner", scope_type: :organization)
    create(:role_permission, role: admin_role, permission: permission)
    create(:role_assignment, user: admin, role: admin_role, assigned_by_user: admin)
  end

  it "lists registration requests, optionally filtered by review_status" do
    submitted = create(:merchant_registration_request)
    create(:merchant_registration_request, review_status: :rejected)

    get "/api/v1/admin/merchant_registration_requests", params: { review_status: "submitted" }, headers: admin_headers

    ids = response.parsed_body.map { |r| r["id"] }
    expect(ids).to contain_exactly(submitted.id)
  end

  it "approves a submitted request and provisions Organization/Merchant/Branch/RoleAssignment" do
    requester = create(:user)
    registration = create(:merchant_registration_request, user: requester, business_name: "Farmacia Central",
                                                            business_type: :pharmacy)

    post "/api/v1/admin/merchant_registration_requests/#{registration.id}/approve", headers: admin_headers

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body["review_status"]).to eq("approved")
    expect(body["organization_id"]).to be_present
    expect(body["merchant_id"]).to be_present
    expect(body["branch_id"]).to be_present

    organization = Organization.find(body["organization_id"])
    expect(organization.status).to eq("active")
    expect(RoleAssignment.exists?(user: requester, organization_id: organization.id)).to be(true)
    expect(AuditEvent.where(action: "merchant_registration.approved").count).to eq(1)
  end

  it "rejects a submitted request with a reason" do
    registration = create(:merchant_registration_request)

    post "/api/v1/admin/merchant_registration_requests/#{registration.id}/reject",
         params: { reason: "datos incompletos" }, headers: admin_headers, as: :json

    expect(response.parsed_body["review_status"]).to eq("rejected")
    expect(response.parsed_body["rejection_reason"]).to eq("datos incompletos")
    expect(AuditEvent.where(action: "merchant_registration.rejected").count).to eq(1)
  end

  it "needs a reason to reject" do
    registration = create(:merchant_registration_request)

    post "/api/v1/admin/merchant_registration_requests/#{registration.id}/reject", headers: admin_headers

    expect(response).to have_http_status(:unprocessable_content)
    expect(registration.reload).to be_submitted
  end

  it "keeps the list, with its contact and payout details, from anyone but admins" do
    create(:merchant_registration_request)

    get "/api/v1/admin/merchant_registration_requests"
    expect(response).to have_http_status(:unauthorized)

    get "/api/v1/admin/merchant_registration_requests", headers: auth_headers_for(create(:user), app_type: "merchant")
    expect(response).to have_http_status(:forbidden)

    get "/api/v1/admin/merchant_registration_requests", headers: admin_headers
    expect(response.parsed_body.sole).to include("payment_document" => "V-12345678", "phone" => start_with("+58"))
  end

  it "denies a non-admin token" do
    registration = create(:merchant_registration_request)
    other_user_headers = auth_headers_for(create(:user), app_type: "merchant")

    post "/api/v1/admin/merchant_registration_requests/#{registration.id}/approve", headers: other_user_headers

    expect(response).to have_http_status(:forbidden)
  end

  it "rejects approving a request twice" do
    registration = create(:merchant_registration_request, review_status: :approved)

    post "/api/v1/admin/merchant_registration_requests/#{registration.id}/approve", headers: admin_headers

    expect(response).to have_http_status(:conflict)
  end
end
