class CreateMerchantRegistrationRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :merchant_registration_requests, id: :uuid do |t|
      t.references :user, null: false, type: :uuid, foreign_key: true
      t.string :review_status, null: false, default: "submitted"
      t.references :reviewed_by_user, type: :uuid, foreign_key: { to_table: :users }
      t.timestamptz :reviewed_at
      t.string :rejection_reason

      t.string :business_name, null: false
      t.string :business_type, null: false
      t.text :description
      t.string :address_reference, null: false
      t.string :zone

      t.string :contact_name
      t.text :tax_id_encrypted
      t.string :person_type

      t.string :payment_bank, null: false
      t.text :payment_phone_encrypted
      t.text :payment_document_encrypted

      # Set once Organizations::ApproveMerchantRegistration approves this
      # request — nil while review_status is "submitted" or "rejected".
      t.references :organization, type: :uuid, foreign_key: true
      t.references :merchant, type: :uuid, foreign_key: true
      t.references :branch, type: :uuid, foreign_key: true

      t.integer :lock_version, null: false, default: 0

      t.timestamps
    end

    add_index :merchant_registration_requests, :review_status
  end
end
