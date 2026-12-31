# Self-service merchant sign-up (Api::V1::Merchant::RegistrationRequestsController)
# reviewed by an admin (Api::V1::Admin::MerchantRegistrationRequestsController).
# Same review_status shape as MobilePaymentSubmission. Approval is handled by
# Organizations::ApproveMerchantRegistration, which is the only place that
# should call #approve! — it's the one that actually has an Organization/
# Merchant/Branch to attach.
class MerchantRegistrationRequest < ApplicationRecord
  belongs_to :user
  belongs_to :reviewed_by_user, class_name: "User", optional: true
  belongs_to :organization, optional: true
  belongs_to :merchant, optional: true
  belongs_to :branch, optional: true

  encrypts :tax_id_encrypted
  encrypts :payment_phone_encrypted
  encrypts :payment_document_encrypted
  alias_attribute :tax_id, :tax_id_encrypted
  alias_attribute :payment_phone, :payment_phone_encrypted
  alias_attribute :payment_document, :payment_document_encrypted

  enum :review_status, { submitted: "submitted", approved: "approved", rejected: "rejected" }, validate: true

  # Kept in lockstep with Merchant#vertical — see decisions.md
  # ("Merchant self-registration's business_type widens Merchant.vertical
  # to 7 values"). A registration's business_type is written straight onto
  # Merchant#vertical on approval, no translation table needed.
  enum :business_type, {
    restaurant: "restaurant", fast_food: "fast_food", bakery: "bakery", pharmacy: "pharmacy",
    grocery: "grocery", liquor_store: "liquor_store", other: "other"
  }, validate: true, prefix: true

  # Nullable and deliberately not `validate: true` — a blank person_type is
  # a legal value (many small Barinas businesses have no formal RIF yet),
  # and Rails enums already reject any non-blank value outside this set.
  enum :person_type, { natural: "natural", juridica: "juridica" }

  validates :business_name, :address_reference, presence: true
  validates :payment_bank, :payment_phone, :payment_document, presence: true

  def approve!(organization:, merchant:, branch:, reviewed_by:)
    update!(review_status: "approved", reviewed_by_user: reviewed_by, reviewed_at: Time.current,
            organization: organization, merchant: merchant, branch: branch)
  end

  def reject!(reason:, reviewed_by:)
    raise ValidationError.new("a rejection needs a reason", code: "reason_required") if reason.blank?

    with_lock do
      raise ConflictError.new("this request has already been reviewed", code: "already_reviewed") unless submitted?

      update!(review_status: "rejected", rejection_reason: reason, reviewed_by_user: reviewed_by,
              reviewed_at: Time.current)
    end
  end
end
