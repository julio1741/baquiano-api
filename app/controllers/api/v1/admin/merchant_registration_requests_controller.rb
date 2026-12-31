module Api
  module V1
    module Admin
      class MerchantRegistrationRequestsController < Api::V1::BaseController
        include Authenticatable

        def index
          authorize MerchantRegistrationRequest
          registrations = MerchantRegistrationRequest.all
          if params[:review_status].present?
            registrations = registrations.where(review_status: params[:review_status])
          end
          render json: registrations.includes(:user).order(:created_at).map { |registration| registration_body(registration) }
        end

        def show
          registration = MerchantRegistrationRequest.find(params[:id])
          authorize registration
          render json: registration_body(registration)
        end

        def approve
          registration = MerchantRegistrationRequest.find(params[:id])
          authorize registration

          Organizations::ApproveMerchantRegistration.call(registration: registration, approved_by: current_user)
          registration.reload
          Audit::RecordEvent.call(
            action: "merchant_registration.approved", resource_type: "MerchantRegistrationRequest",
            resource_id: registration.id, organization: registration.organization,
            metadata: { user_id: registration.user_id, merchant_id: registration.merchant_id,
                        branch_id: registration.branch_id },
            request: request
          )
          render json: registration_body(registration)
        end

        def reject
          registration = MerchantRegistrationRequest.find(params[:id])
          authorize registration

          registration.reject!(reason: params[:reason], reviewed_by: current_user)
          Audit::RecordEvent.call(
            action: "merchant_registration.rejected", resource_type: "MerchantRegistrationRequest",
            resource_id: registration.id, metadata: { reason: params[:reason] }, request: request
          )
          render json: registration_body(registration)
        end

        private

        def registration_body(registration)
          {
            id: registration.id,
            user_id: registration.user_id,
            review_status: registration.review_status,
            business_name: registration.business_name,
            business_type: registration.business_type,
            description: registration.description,
            address_reference: registration.address_reference,
            zone: registration.zone,
            contact_name: registration.contact_name,
            phone: Phone.e164(registration.user.phone_country_code, registration.user.phone_number),
            person_type: registration.person_type,
            tax_id: registration.tax_id,
            payment_bank: registration.payment_bank,
            payment_phone: registration.payment_phone,
            payment_document: registration.payment_document,
            organization_id: registration.organization_id,
            merchant_id: registration.merchant_id,
            branch_id: registration.branch_id,
            reviewed_by_user_id: registration.reviewed_by_user_id,
            reviewed_at: registration.reviewed_at,
            rejection_reason: registration.rejection_reason,
            created_at: registration.created_at
          }
        end
      end
    end
  end
end
