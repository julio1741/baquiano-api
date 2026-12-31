namespace :demo do
  desc "Create fictional restaurants to try the ordering flow (development only)"
  task seed: :environment do
    abort "demo:seed only runs in development" unless Rails.env.development?

    point = RGeo::Geographic.spherical_factory(srid: 4326)
    city = City.find_by!(name: "Barinas")
    geometry = Zone.find_by!(city: city, code: "barinas-centro").geometry
    menus = {
      "Arepera Demo" => [ "restaurant", -70.207, 8.622, true, {
        "Arepas" => [ [ "Reina pepiada", "Pollo, aguacate y mayonesa", 450_00 ], [ "Pabellón", "Carne mechada, caraotas y tajadas", 520_00 ] ],
        "Bebidas" => [ [ "Papelón con limón", "Vaso grande", 150_00 ] ]
      } ],
      "Pizzería Demo" => [ "fast_food", -70.215, 8.630, false, {
        "Pizzas" => [ [ "Margarita", "Salsa, queso y albahaca", 1_200_00 ], [ "Jamón y maíz", "Para compartir", 1_450_00 ] ]
      } ]
    }

    menus.each do |name, (vertical, longitude, latitude, cash, categories)|
      slug = name.parameterize
      next puts("#{name}: already there") if Branch.exists?(slug: slug)

      ActiveRecord::Base.transaction do
        organization = Organization.create!(legal_name: name, display_name: name, organization_type: "merchant",
                                            status: "active", default_currency: "VES")
        merchant = Merchant.create!(organization: organization, slug: slug, vertical: vertical, status: "active",
                                    accepts_baquiano_couriers: true)
        branch = Branch.create!(organization: organization, merchant: merchant, name: name, slug: slug,
                                status: "active", delivery_model: "baquiano", address_text: "Dirección de ejemplo, Barinas",
                                location: point.point(longitude, latitude), preparation_time_minutes: 25,
                                accepts_cash: cash, accepts_mobile_payment: true)
        ServiceArea.create!(branch: branch, city: city, name: "#{name} (demo)", geometry: geometry)
        catalog = Catalog.create!(branch: branch, name: "Menú")
        categories.each_with_index do |(category_name, products), position|
          category = Category.create!(catalog: catalog, name: category_name, position: position)
          products.each do |product_name, description, price|
            Product.create!(catalog: catalog, category: category, sku: product_name.parameterize, name: product_name,
                            description: description, product_type: "food", base_price_amount: price, currency: "VES")
          end
        end
        Catalogs::PublishCatalog.call(catalog: catalog)
      end
      puts "#{name}: created"
    end

    # Sign in to each app with these numbers; the OTP comes back in the response.
    staff = lambda do |phone, first_name|
      User.find_by_phone("58", phone) ||
        User.create!(phone_country_code: "58", phone_number: phone, first_name: first_name, last_name: "Demo",
                     status: "active", phone_verified_at: Time.current)
    end
    admin = staff.call("4120000001", "Admin")
    owner = staff.call("4120000002", "Comercio")
    rider = staff.call("4120000003", "Repartidor")

    RoleAssignment.find_or_create_by!(user: admin, role: Role.find_by!(code: "platform_admin")) do |assignment|
      assignment.assigned_by_user = admin
      assignment.starts_at = Time.current
    end
    Branch.where(slug: menus.keys.map(&:parameterize)).find_each do |branch|
      RoleAssignment.find_or_create_by!(user: owner, role: Role.find_by!(code: "merchant_owner"),
                                        organization_id: branch.organization_id) do |assignment|
        assignment.assigned_by_user = admin
        assignment.starts_at = Time.current
      end
    end
    Courier.find_or_create_by!(user: rider) do |courier|
      courier.courier_type = "baquiano"
      courier.status = "active"
      courier.approval_status = "approved"
      courier.cash_enabled = true
      courier.maximum_cash_exposure = 50_000_00
    end
    puts "Staff: admin 4120000001, comercio 4120000002, repartidor 4120000003"
  end
end
