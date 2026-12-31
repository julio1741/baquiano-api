require "rails_helper"

RSpec.describe "Merchant self-service registration", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user, app_type: "merchant") }

  let(:valid_params) do
    {
      idempotency_key: "reg-key-1",
      business_name: "Abasto El Sabor",
      business_type: "grocery",
      description: "Abasto de barrio",
      address_reference: "Frente a la plaza, Barinas",
      zone: "Centro",
      contact_name: "Maria Perez",
      payment_bank: "Banesco",
      payment_phone: "4141234567",
      payment_document: "V-12345678"
    }
  end

  it "creates a submitted registration request for the authenticated user" do
    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    expect(response.parsed_body["review_status"]).to eq("submitted")
    expect(MerchantRegistrationRequest.sole.user).to eq(user)
  end

  it "replays the same resource for a repeated idempotency_key with the same body" do
    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json
    first_id = response.parsed_body["id"]

    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    expect(response.parsed_body["id"]).to eq(first_id)
    expect(MerchantRegistrationRequest.count).to eq(1)
  end

  it "rejects a replayed idempotency_key with a different body" do
    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json

    post "/api/v1/merchant/registration_requests", params: valid_params.merge(business_name: "Otro nombre"),
                                                     headers: headers, as: :json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body["error"]["code"]).to eq("idempotency_key_conflict")
  end

  it "denies a second submission while one is already pending" do
    create(:merchant_registration_request, user: user)

    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json

    expect(response).to have_http_status(:forbidden)
  end

  it "allows a new submission after a previous one was rejected" do
    create(:merchant_registration_request, user: user, review_status: :rejected)

    post "/api/v1/merchant/registration_requests", params: valid_params, headers: headers, as: :json

    expect(response).to have_http_status(:created)
  end

  it "returns a validation error when required fields are missing" do
    post "/api/v1/merchant/registration_requests", params: valid_params.except(:payment_bank),
                                                     headers: headers, as: :json

    expect(response).to have_http_status(:unprocessable_content)
  end
end
