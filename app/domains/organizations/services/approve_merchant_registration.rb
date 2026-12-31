module Organizations
  # Turns a submitted MerchantRegistrationRequest into a real, usable
  # merchant account: Organization + Merchant + Branch + the
  # RoleAssignment that lets the requester's already-OTP-verified User
  # operate it. See decisions.md for why the Branch gets a provisional
  # Barinas centroid instead of a real address pin.
  class ApproveMerchantRegistration
    # Rough centroid of the placeholder Barinas bounding box seeded in
    # db/seeds.rb (-70.35..-70.10, 8.55..8.75) — not a real address, just
    # something inside city limits so the NOT NULL geography column has a
    # value until an admin sets the real one via Admin::BranchesController#update.
    PROVISIONAL_BARINAS_CENTROID = RGeo::Geographic.spherical_factory(srid: 4326).point(-70.225, 8.65)

    def self.call(...) = new(...).call

    def initialize(registration:, approved_by:)
      @registration = registration
      @approved_by = approved_by
    end

    def call
      unless @registration.submitted?
        raise ConflictError.new("this request has already been reviewed", code: "already_reviewed")
      end

      ActiveRecord::Base.transaction do
        organization = create_organization!
        merchant = create_merchant!(organization)
        branch = create_branch!(organization, merchant)

        AccessControl::AssignRole.call(
          user: @registration.user, role: merchant_owner_role, assigned_by: @approved_by,
          organization_id: organization.id
        )

        @registration.approve!(organization: organization, merchant: merchant, branch: branch,
                                reviewed_by: @approved_by)
      end

      @registration
    end

    private

    def merchant_owner_role
      Role.find_by!(code: "merchant_owner")
    end

    def create_organization!
      organization = Organization.create!(
        legal_name: @registration.business_name, display_name: @registration.business_name,
        organization_type: "merchant", default_currency: "VES", tax_identifier: @registration.tax_id
      )
      organization.approve!
      organization
    end

    def create_merchant!(organization)
      ::Merchant.create!(
        organization: organization, slug: unique_merchant_slug, description: @registration.description,
        vertical: @registration.business_type, status: "active"
      )
    end

    def create_branch!(organization, merchant)
      Branch.create!(
        organization: organization, merchant: merchant, name: @registration.business_name,
        slug: "#{merchant.slug}-principal", status: "active", delivery_model: "baquiano",
        address_text: @registration.address_reference, address_reference: @registration.zone,
        location: PROVISIONAL_BARINAS_CENTROID, needs_geolocation: true
      )
    end

    def unique_merchant_slug
      base = @registration.business_name.parameterize
      return base unless ::Merchant.exists?(slug: base)

      "#{base}-#{SecureRandom.hex(3)}"
    end
  end
end
