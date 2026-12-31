module Api
  module V1
    module Merchant
      class RegistrationRequestsController < Api::V1::BaseController
        include Authenticatable

        def create
          # authorize + save both live inside the idempotency block: a
          # replay of the same (actor, key, body) must short-circuit to the
          # already-created record without re-running #already_registered?
          # against the record it itself created.
          created = Idempotency::Perform.call(
            actor: current_user, operation: "merchant_registration_request.create",
            key: idempotency_key, request_digest: request_digest
          ) do
            registration = MerchantRegistrationRequest.new(registration_params.merge(user: current_user))
            authorize registration
            registration.save!
            registration
          end

          render json: registration_body(created), status: :created
        end

        private

        def idempotency_key
          params.require(:idempotency_key)
        end

        def request_digest
          Digest::SHA256.hexdigest(registration_params.to_h.to_json)
        end

        def registration_params
          params.permit(:business_name, :business_type, :description, :address_reference, :zone,
                        :contact_name, :tax_id, :person_type, :payment_bank, :payment_phone, :payment_document)
        end

        def registration_body(registration)
          {
            id: registration.id,
            review_status: registration.review_status,
            business_name: registration.business_name,
            business_type: registration.business_type,
            created_at: registration.created_at
          }
        end
      end
    end
  end
end
