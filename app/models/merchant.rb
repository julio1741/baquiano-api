class Merchant < ApplicationRecord
  belongs_to :organization
  has_many :branches, dependent: :restrict_with_error
  has_many :settlements, as: :beneficiary, dependent: :restrict_with_error

  # Widened from 3 to 7 values for merchant self-registration (see
  # decisions.md) — pideloya-web's public sign-up form offers 7 Spanish
  # business-type options with no narrower grouping that made product
  # sense, so the enum grew to match instead of lossily collapsing them.
  enum :vertical, {
    restaurant: "restaurant", fast_food: "fast_food", bakery: "bakery", pharmacy: "pharmacy",
    grocery: "grocery", liquor_store: "liquor_store", other: "other"
  }, validate: true
  enum :status, { pending: "pending", active: "active", suspended: "suspended" }, validate: true

  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9-]+\z/ }
  validates :commission_rate_basis_points, numericality: { in: 0..10_000 }, allow_nil: true
end
