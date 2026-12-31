namespace :pilot do
  admin = lambda do
    RoleAssignment.joins(:role).where(roles: { code: "platform_admin" }, revoked_at: nil).order(:created_at).first&.user ||
      abort("Primero crea un administrador con pilot:admin")
  end

  desc "Give someone access to the admin console: TELEFONO=0412... NOMBRE=... APELLIDO=..."
  task admin: :environment do
    phone, first_name, last_name = ENV.values_at("TELEFONO", "NOMBRE", "APELLIDO")
    abort "Faltan TELEFONO, NOMBRE o APELLIDO" if [ phone, first_name, last_name ].any?(&:blank?)
    national = phone.gsub(/\D/, "").delete_prefix("58").delete_prefix("0")
    abort "TELEFONO tiene que ser un celular como 0412-1234567" unless national.match?(/\A4\d{9}\z/)

    user = User.find_by_phone("58", national) ||
           User.create!(phone_country_code: "58", phone_number: national, status: "active",
                        first_name: first_name, last_name: last_name)
    role = Role.find_by!(code: "platform_admin")
    if RoleAssignment.exists?(user: user, role: role, revoked_at: nil)
      puts "#{user.first_name} #{user.last_name} ya es administrador"
    else
      AccessControl::AssignRole.call(user: user, role: role, assigned_by: user)
      puts "Listo: #{user.first_name} #{user.last_name} puede entrar al admin"
    end
  end

  desc "Print a login code, for someone who can't receive it: TELEFONO=0412..."
  task login_code: :environment do
    national = ENV["TELEFONO"].to_s.gsub(/\D/, "").delete_prefix("58").delete_prefix("0")
    abort "TELEFONO tiene que ser un celular como 0412-1234567" unless national.match?(/\A4\d{9}\z/)

    code = OtpChallenge.generate_code
    OtpChallenge.create!(phone_digest: BlindIndex.digest(Phone.e164("58", national)), purpose: "sign_in",
                         code_digest: BlindIndex.digest(code), expires_at: Identity::RequestOtp::EXPIRY.from_now)
    puts "Código: #{code} (vence en 5 minutos)"
  end

  desc "Set the flat delivery fee in bolívares: MONTO=250.50"
  task delivery_fee: :environment do
    amount = ENV["MONTO"].to_s.tr(",", ".")
    abort "MONTO tiene que ser un número como 250 o 250,50" unless amount.match?(/\A\d+(\.\d{1,2})?\z/)

    rule = DeliveryFeeRule.where(city: City.find_by!(name: "Barinas"), active: true).order(:created_at).first!
    rule.update!(calculation_type: "fixed", base_amount: (BigDecimal(amount) * 100).to_i)
    puts "Listo: cada entrega cuesta Bs #{format('%.2f', rule.base_amount / 100.0).tr('.', ',')}"
  end

  desc "Check the pilot spreadsheets without saving: DIR=folder"
  task check: :environment do
    run_pilot_load(admin.call, save: false)
  end

  desc "Load the pilot spreadsheets: DIR=folder"
  task load: :environment do
    run_pilot_load(admin.call, save: true)
  end

  desc "Load the sample shop for the free test environment, with the PRUEBA_* phones"
  task demo: :environment do
    phones = ENV.values_at("PRUEBA_ADMIN", "PRUEBA_COMERCIO", "PRUEBA_REPARTIDOR").map { |phone| phone.to_s.strip }
    abort "Faltan PRUEBA_ADMIN, PRUEBA_COMERCIO o PRUEBA_REPARTIDOR" if phones.any?(&:blank?)

    ENV.update("TELEFONO" => phones[0], "NOMBRE" => "Admin", "APELLIDO" => "Prueba")
    Rake::Task["pilot:admin"].invoke
    Dir.mktmpdir do |directory|
      Rails.root.glob("docs/piloto/plantillas/*.csv").each do |file|
        File.write(File.join(directory, file.basename), file.read.gsub("0412-0000001", phones[1]).gsub("0414-0000002", phones[2]))
      end
      ENV["DIR"] = directory
      Rake::Task["pilot:load"].invoke
    end
  end

  def run_pilot_load(admin, save:)
    directory = ENV["DIR"].presence || abort("Falta DIR, la carpeta con los archivos")
    abort "No existe la carpeta #{directory}" unless Dir.exist?(directory)

    result = Pilot::LoadFromCsv.call(directory: directory, assigned_by: admin, save: save)
    if result.errors.any?
      puts "Hay que corregir #{result.errors.size}; no se guardó nada:", result.errors.map { |error| "  - #{error}" }
      exit 1
    end
    puts result.changes.map { |change| "  - #{change}" }
    puts result.saved ? "Guardado." : "Todo en orden. Era una revisión: no se guardó nada."
  end
end
