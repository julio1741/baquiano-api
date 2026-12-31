FactoryBot.define do
  factory :merchant_registration_request do
    user
    sequence(:business_name) { |n| "Comercio #{n}" }
    business_type { :restaurant }
    address_reference { "Frente a la plaza Bolivar, Barinas" }
    payment_bank { "Banco de Venezuela" }
    payment_phone { "4141234567" }
    payment_document { "V-12345678" }
  end
end
