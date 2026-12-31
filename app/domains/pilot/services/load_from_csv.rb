require "csv"

module Pilot
  # Loads the pilot's shops, menus and couriers from three spreadsheets saved
  # as CSV (docs/piloto). The files are the source of truth: loading them
  # again updates what's there instead of duplicating it, and a product
  # missing from a shop's menu stops being sold.
  #
  # All or nothing: with any row in error, nothing is saved. Messages are in
  # Spanish because the operator reads them.
  class LoadFromCsv
    Result = Struct.new(:errors, :changes, :saved, keyword_init: true)
    class RowError < StandardError; end

    COUNTRY_CODE = "58"
    CURRENCY = "VES"
    VERTICALS = {
      "restaurante" => "restaurant", "comida-rapida" => "fast_food", "panaderia" => "bakery",
      "abasto" => "grocery", "otro" => "other"
    }.freeze
    HEADERS = {
      "comercios.csv" => %w[nombre tipo telefono_dueno nombre_dueno apellido_dueno direccion latitud longitud
                            radio_km minutos_preparacion efectivo pago_movil],
      "menu.csv" => %w[comercio categoria producto descripcion precio],
      "repartidores.csv" => %w[telefono nombre apellido efectivo tope_efectivo]
    }.freeze
    CIRCLE_POINTS = 48
    METERS_PER_DEGREE = 111_320.0

    def self.call(...) = new(...).call

    def initialize(directory:, assigned_by:, save: false)
      @directory = Pathname(directory)
      @assigned_by = assigned_by
      @save = save
      @errors = []
      @changes = []
    end

    def call
      ActiveRecord::Base.transaction do
        each_row("comercios.csv") { |row| load_shop(row) }
        load_menus
        each_row("repartidores.csv") { |row| load_courier(row) }
        raise ActiveRecord::Rollback unless save?
      end
      Result.new(errors: @errors, changes: @changes, saved: save?)
    end

    private

    def save? = @save && @errors.empty?

    # --- Shops -------------------------------------------------------------

    def load_shop(row)
      name = required(row, "nombre")
      slug = name.parameterize
      raise RowError, "#{name} está repetido" unless (@shops ||= Set.new).add?(slug)

      location = location_from(row)
      owner = find_or_create_user(row, "telefono_dueno", "nombre_dueno", "apellido_dueno")
      merchant = ::Merchant.find_by(slug: slug)
      ensure_same_owner!(merchant, owner) if merchant
      branch = merchant ? merchant.branches.order(:created_at).first! : build_branch(name, slug, row)

      @changes << "#{merchant ? 'Actualiza' : 'Crea'} el comercio #{name}"
      branch.merchant.update!(vertical: vertical_from(row))
      branch.update!(
        name: name, address_text: required(row, "direccion"), location: location, needs_geolocation: false,
        preparation_time_minutes: positive_integer(row, "minutos_preparacion"),
        accepts_cash: yes?(row, "efectivo"), accepts_mobile_payment: yes?(row, "pago_movil")
      )
      raise RowError, "tiene que aceptar efectivo o Pago Móvil" unless branch.accepts_cash || branch.accepts_mobile_payment

      save_coverage(branch, positive_decimal(row, "radio_km") * 1_000)
      make_owner(owner, branch.organization)
    end

    def build_branch(name, slug, row)
      organization = Organization.create!(legal_name: name, display_name: name, organization_type: "merchant",
                                          status: "active", default_currency: CURRENCY)
      merchant = ::Merchant.create!(organization: organization, slug: slug, vertical: vertical_from(row),
                                    status: "active", accepts_baquiano_couriers: true)
      Branch.new(organization: organization, merchant: merchant, slug: slug, status: "active",
                 delivery_model: "baquiano")
    end

    def vertical_from(row)
      VERTICALS.fetch(required(row, "tipo").parameterize) do
        raise RowError, "tipo tiene que ser uno de: restaurante, comida rápida, panadería, abasto, otro"
      end
    end

    # Two shops can share a name; without this the second would overwrite the first.
    def ensure_same_owner!(merchant, owner)
      return if owner_role_assignments(owner, merchant.organization).exists?

      raise RowError, "ya existe un comercio con ese nombre y otro dueño; usa un nombre distinto o el teléfono original"
    end

    def make_owner(user, organization)
      return if owner_role_assignments(user, organization).exists?

      AccessControl::AssignRole.call(user: user, role: owner_role, assigned_by: @assigned_by,
                                     organization_id: organization.id)
    end

    def owner_role_assignments(user, organization)
      RoleAssignment.where(user: user, role: owner_role, organization_id: organization.id, revoked_at: nil)
    end

    def owner_role = @owner_role ||= Role.find_by!(code: "merchant_owner")

    # --- Coverage ----------------------------------------------------------

    def location_from(row)
      latitude = decimal(row, "latitud")
      longitude = decimal(row, "longitud")
      inside = city.zones.where("ST_Covers(geometry, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography)",
                                longitude, latitude).exists?
      raise RowError, "la ubicación queda fuera de Barinas (¿latitud y longitud al revés?)" unless inside

      geo.point(longitude, latitude)
    end

    def save_coverage(branch, meters)
      area = branch.service_areas.order(:created_at).first || branch.service_areas.build(city: city)
      area.update!(name: "#{branch.name}: a #{(meters / 1_000.0).round(1)} km", geometry: circle(branch.location, meters),
                   active: true)
    end

    def circle(center, meters)
      latitude_radius = meters / METERS_PER_DEGREE
      longitude_radius = latitude_radius / Math.cos(center.y * Math::PI / 180)
      points = Array.new(CIRCLE_POINTS) do |i|
        angle = 2 * Math::PI * i / CIRCLE_POINTS
        geo.point(center.x + longitude_radius * Math.cos(angle), center.y + latitude_radius * Math.sin(angle))
      end
      geo.multi_polygon([ geo.polygon(geo.linear_ring(points + [ points.first ])) ])
    end

    def geo = @geo ||= RGeo::Geographic.spherical_factory(srid: 4326)
    def city = @city ||= City.find_by!(name: "Barinas")

    # --- Menus -------------------------------------------------------------

    def load_menus
      @menus = {}
      each_row("menu.csv") { |row| load_product(row) }
      return if @errors.any? # a half-read menu would switch off the unread products

      @menus.each_value { |menu| finish_menu(menu) }
    end

    def load_product(row)
      menu = menu_for(required(row, "comercio"))
      name = required(row, "producto")
      sku = name.parameterize
      raise RowError, "#{name} está repetido en ese comercio" if menu[:skus].include?(sku)

      price = money(row, "precio")
      product = menu[:catalog].products.find_or_initialize_by(sku: sku)
      product.update!(category: category_for(menu, required(row, "categoria")), name: name,
                      description: row["descripcion"].presence, product_type: "food", base_price_amount: price,
                      currency: CURRENCY, active: true)
      menu[:skus] << sku
    end

    def menu_for(shop_name)
      slug = shop_name.parameterize
      @menus[slug] ||= begin
        branch = ::Merchant.find_by(slug: slug)&.branches&.order(:created_at)&.first
        raise RowError, "no existe el comercio #{shop_name}; agrégalo en comercios.csv" unless branch

        catalog = branch.catalogs.find_by(status: "published") || branch.catalogs.order(:created_at).first ||
                  branch.catalogs.create!(name: "Menú")
        { shop: branch.name, catalog: catalog, skus: [], categories: [] }
      end
    end

    def category_for(menu, name)
      category = menu[:catalog].categories.detect { |existing| existing.name == name } ||
                 menu[:catalog].categories.build(name: name)
      unless menu[:categories].include?(category)
        category.update!(position: menu[:categories].size, active: true)
        menu[:categories] << category
      end
      category
    end

    def finish_menu(menu)
      catalog = menu[:catalog]
      removed = catalog.products.where(active: true).where.not(sku: menu[:skus])
      @changes << "#{menu[:shop]}: #{menu[:skus].size} productos"
      @changes << "#{menu[:shop]}: deja de vender #{removed.pluck(:name).join(', ')}" if removed.exists?
      removed.find_each { |product| product.update!(active: false) }
      Catalogs::PublishCatalog.call(catalog: catalog)
    end

    # --- Couriers ----------------------------------------------------------

    def load_courier(row)
      user = find_or_create_user(row, "telefono", "nombre", "apellido")
      cash = yes?(row, "efectivo")
      limit = cash ? money(row, "tope_efectivo") : 0
      courier = user.courier || ::Courier.new(user: user, courier_type: "baquiano", risk_level: "standard")
      name = "#{user.first_name} #{user.last_name}"
      raise RowError, "#{name} está suspendido; reactívalo antes de cargarlo" if courier.suspended?

      @changes << "#{courier.persisted? ? 'Actualiza' : 'Crea'} al repartidor #{name}"
      courier.update!(cash_enabled: cash, maximum_cash_exposure: limit)
      courier.approve! unless courier.approval_status_approved? && courier.active?
      courier.cash_balances.where(currency: CURRENCY).find_each { |balance| balance.update!(exposure_limit: limit) }
    end

    # --- Rows and values ---------------------------------------------------

    def each_row(file)
      path = @directory.join(file)
      return @changes << "Sin #{file}: no se toca" unless path.exist?

      table = parse(path)
      missing = HEADERS.fetch(file) - table.headers.compact
      return @errors << "#{file}: faltan las columnas #{missing.join(', ')}" if missing.any?

      table.each.with_index(2) do |row, line|
        next if row.fields.all?(&:blank?)

        # A savepoint, so one bad row doesn't stop the rest from being checked.
        ActiveRecord::Base.transaction(requires_new: true) { yield row }
      rescue RowError, ActiveRecord::RecordInvalid => e
        @errors << "#{file}, fila #{line}: #{e.message}"
      end
    rescue CSV::MalformedCSVError => e
      @errors << "#{file}: no se puede leer (#{e.message})"
    end

    # Excel in Spanish separates with ";" and may save as Windows-1252.
    def parse(path)
      text = path.binread.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF")
      text = text.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8) unless text.valid_encoding?
      header = text.lines.first.to_s
      CSV.parse(text, headers: true, col_sep: header.count(";") > header.count(",") ? ";" : ",",
                      header_converters: ->(name) { name.to_s.strip.downcase }, converters: ->(value) { value&.strip })
    end

    def find_or_create_user(row, phone_column, first_name_column, last_name_column)
      phone = required(row, phone_column).gsub(/[\s.\-]/, "").delete_prefix("+58").delete_prefix("0")
      raise RowError, "#{phone_column} tiene que ser un celular como 0412-1234567" unless phone.match?(/\A4\d{9}\z/)

      User.find_by_phone(COUNTRY_CODE, phone) ||
        User.create!(phone_country_code: COUNTRY_CODE, phone_number: phone, status: "active",
                     first_name: required(row, first_name_column), last_name: required(row, last_name_column))
    end

    def required(row, column)
      row[column].presence || raise(RowError, "falta #{column}")
    end

    def yes?(row, column)
      case required(row, column).downcase
      when "si", "sí" then true
      when "no" then false
      else raise RowError, "#{column} tiene que ser si o no"
      end
    end

    def decimal(row, column)
      Float(required(row, column).tr(",", "."))
    rescue ArgumentError
      raise RowError, "#{column} no es un número"
    end

    def positive_decimal(row, column)
      decimal(row, column).tap { |value| raise RowError, "#{column} tiene que ser mayor que cero" unless value.positive? }
    end

    def positive_integer(row, column)
      value = required(row, column)
      raise RowError, "#{column} tiene que ser un número entero" unless value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    # "450", "1.200", "1.200,50" or "450.5" bolívares, in céntimos. A dot
    # followed by exactly three digits separates thousands.
    def money(row, column)
      value = required(row, column).delete_prefix("Bs").strip
      normalized =
        case value
        when /\A\d{1,3}(\.\d{3})+(,\d{1,2})?\z/, /\A\d+(,\d{1,2})?\z/ then value.delete(".").tr(",", ".")
        when /\A\d+\.\d{1,2}\z/ then value
        else raise RowError, "#{column} no se entiende: escríbelo como 1.200,50"
        end
      amount = (BigDecimal(normalized) * 100).to_i
      raise RowError, "#{column} tiene que ser mayor que cero" unless amount.positive?

      amount
    end
  end
end
