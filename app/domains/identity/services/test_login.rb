module Identity
  # Lets a closed list of phones log in with one shared code while there is no
  # provider to deliver real ones. Only for the free test environment
  # (render.yaml), which holds sample data. Off unless both variables are set;
  # deploy/compose.yaml never sets them.
  module TestLogin
    PHONES = %w[PRUEBA_ADMIN PRUEBA_COMERCIO PRUEBA_REPARTIDOR PRUEBA_CLIENTES].freeze

    def self.code_for(e164)
      code = ENV["PRUEBA_CODIGO"].to_s
      code if code.match?(/\A\d{6}\z/) && phones.include?(e164)
    end

    def self.phones
      ENV.values_at(*PHONES).compact.flat_map { |list| list.split(",") }.filter_map do |phone|
        Phone.e164("58", phone.gsub(/\D/, "").delete_prefix("58"))
      end
    end
  end
end
