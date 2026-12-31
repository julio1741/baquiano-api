require "rails_helper"

RSpec.describe Organizations::ApproveMerchantRegistration do
  let(:admin) { create(:user) }
  let(:requester) { create(:user) }

  before do
    create(:role, code: "merchant_owner", scope_type: :organization)
  end

  it "creates an Organization, Merchant, Branch and RoleAssignment, and marks the request approved" do
    registration = create(:merchant_registration_request, user: requester, business_name: "Panadería La Espiga",
                                                            business_type: :bakery, zone: "Centro",
                                                            tax_id: "J-12345678-9")

    result = described_class.call(registration: registration, approved_by: admin)

    expect(result.review_status).to eq("approved")
    expect(result.reviewed_by_user).to eq(admin)

    organization = result.organization
    expect(organization.status).to eq("active")
    expect(organization.organization_type).to eq("merchant")
    expect(organization.legal_name).to eq("Panadería La Espiga")
    expect(organization.tax_identifier).to eq("J-12345678-9")

    merchant = result.merchant
    expect(merchant.organization).to eq(organization)
    expect(merchant.vertical).to eq("bakery")
    expect(merchant.status).to eq("active")

    branch = result.branch
    expect(branch.organization).to eq(organization)
    expect(branch.merchant).to eq(merchant)
    expect(branch.needs_geolocation).to be(true)
    expect(branch.address_text).to eq(registration.address_reference)
    expect(branch.location).not_to be_nil

    assignment = RoleAssignment.find_by(user: requester, organization_id: organization.id)
    expect(assignment.role.code).to eq("merchant_owner")
  end

  it "raises a ConflictError when the request was already reviewed" do
    registration = create(:merchant_registration_request, user: requester, review_status: :approved)

    expect { described_class.call(registration: registration, approved_by: admin) }.to raise_error(ConflictError)
  end

  it "disambiguates the merchant slug when two businesses share a name" do
    create(:merchant, slug: "panaderia-la-espiga")
    registration = create(:merchant_registration_request, user: requester, business_name: "Panadería La Espiga")

    result = described_class.call(registration: registration, approved_by: admin)

    expect(result.merchant.slug).not_to eq("panaderia-la-espiga")
    expect(result.merchant.slug).to start_with("panaderia-la-espiga-")
  end
end
