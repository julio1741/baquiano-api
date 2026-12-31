class MerchantRegistrationRequestPolicy < ApplicationPolicy
  def index? = has_permission?("organizations:manage")
  def show? = has_permission?("organizations:manage") || own_request?
  # Self-service: blocked only by an existing submitted (still pending) or
  # already-approved request from this same user — a rejected one doesn't
  # count, so the user can resubmit. See CourierPolicy#create? for the same
  # own_record? shape.
  def create? = !already_registered?
  def approve? = has_permission?("organizations:manage")
  def reject? = has_permission?("organizations:manage")

  private

  def own_request?
    record.user_id == user.id
  end

  def already_registered?
    record.user.merchant_registration_requests.where(review_status: %w[submitted approved]).exists?
  end
end
