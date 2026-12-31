class AddNeedsGeolocationToBranches < ActiveRecord::Migration[8.1]
  def change
    # Set true by Organizations::ApproveMerchantRegistration when it has to
    # create a Branch without a real address pin (see decisions.md —
    # "Merchant self-registration approves with a provisional Branch
    # location"). Cleared by Admin::BranchesController#update once an admin
    # supplies real latitude/longitude.
    add_column :branches, :needs_geolocation, :boolean, null: false, default: false
  end
end
