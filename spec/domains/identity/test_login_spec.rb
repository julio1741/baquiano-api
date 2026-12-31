require "rails_helper"

RSpec.describe Identity::TestLogin do
  def with_env(values)
    before = ENV.to_h
    ENV.update(values)
    yield
  ensure
    ENV.replace(before)
  end

  it "gives the shared code only to the listed phones" do
    with_env("PRUEBA_CODIGO" => "482913", "PRUEBA_ADMIN" => "0412-1234567", "PRUEBA_CLIENTES" => "4141234567, 0424 1234567") do
      expect(described_class.code_for("+584121234567")).to eq("482913")
      expect(described_class.code_for("+584241234567")).to eq("482913")
      expect(described_class.code_for("+584129999999")).to be_nil
    end
  end

  it "is off without a valid code" do
    [ nil, "", "1234" ].each do |code|
      with_env("PRUEBA_CODIGO" => code, "PRUEBA_ADMIN" => "04121234567") do
        expect(described_class.code_for("+584121234567")).to be_nil
      end
    end
  end
end
