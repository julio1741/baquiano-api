require "rails_helper"

RSpec.describe Pilot::LoadFromCsv do
  let(:directory) { Pathname(Dir.mktmpdir) }
  let(:admin) { create(:user) }
  let(:templates) { Rails.root.join("docs/piloto/plantillas") }

  before do
    create(:role, code: "merchant_owner", scope_type: :organization)
    box = "MULTIPOLYGON(((-70.35 8.55, -70.10 8.55, -70.10 8.75, -70.35 8.75, -70.35 8.55)))"
    create(:zone, city: create(:city, name: "Barinas"), geometry: box)
    FileUtils.cp(Dir[templates.join("*.csv")], directory)
  end

  after { FileUtils.remove_entry(directory) }

  def load(save: true) = described_class.call(directory: directory, assigned_by: admin, save: save)

  def edit(file)
    path = directory.join(file)
    path.write(yield(path.read))
  end

  it "loads the templates into a shop that can actually take orders" do
    result = load
    expect(result).to have_attributes(errors: [], saved: true)

    branch = Branch.sole
    near = create(:address, location: "POINT(-70.21 8.63)")
    far = create(:address, location: "POINT(-70.12 8.70)")
    expect { Orders::EnsureBranchCanServe.call(branch: branch, address: near) }.not_to raise_error
    expect { Orders::EnsureBranchCanServe.call(branch: branch, address: far) }.to raise_error(ConflictError)
    expect(branch.catalogs.sole).to be_published
    expect(Product.order(:created_at).pluck(:name, :base_price_amount))
      .to eq([ [ "Reina pepiada", 1_200_50 ], [ "Papelón con limón", 350_00 ] ])
    expect(User.find_by_phone("58", "4120000001").role_assignments.sole.organization_id).to eq(branch.organization_id)
    expect(Courier.sole).to have_attributes(status: "active", approval_status: "approved", cash_enabled: true,
                                            maximum_cash_exposure: 20_000_00)
  end

  it "saves nothing when only checking" do
    expect(load(save: false)).to have_attributes(errors: [], saved: false)
    expect([ Branch.count, Product.count, Courier.count ]).to eq([ 0, 0, 0 ])
  end

  it "updates instead of duplicating, and stops selling what left the menu" do
    load
    edit("menu.csv") { |text| text.lines.reject { |line| line.include?("Papelón") }.join.sub("1.200,50", "1.300") }
    result = load

    expect(result.changes).to include("Ejemplo Arepas: deja de vender Papelón con limón")
    expect([ Branch.count, ServiceArea.count, Courier.count, RoleAssignment.count ]).to all(eq(1))
    expect(Product.where(active: true).sole.base_price_amount).to eq(1_300_00)
  end

  it "reads what Excel in Spanish saves" do
    edit("repartidores.csv") { |text| text.tr(",", ";").sub("Luis", "Núñez") }
    path = directory.join("repartidores.csv")
    path.binwrite(path.read.encode("Windows-1252"))

    expect(load.errors).to be_empty
    expect(Courier.sole.user.first_name).to eq("Núñez")
  end

  it "reports every bad row and saves nothing" do
    edit("comercios.csv") { |text| text + text.lines.last.sub("Ejemplo Arepas", "Otro").sub("8.622,-70.207", "-70.207,8.622") }
    edit("menu.csv") { |text| "#{text}Ejemplo Arepas,Arepas,Dominó,,12.34.5\nNo Existe,Arepas,Dominó,,500\n" }
    edit("repartidores.csv") { |text| text.sub("0414-0000002", "4.14E+09") }

    expect(load.errors).to match([
      /comercios.csv, fila 3: .*fuera de Barinas/, /menu.csv, fila 4: precio no se entiende/,
      /menu.csv, fila 5: no existe el comercio/, /repartidores.csv, fila 2: telefono/
    ])
    expect([ Branch.count, Product.count, User.where.not(id: admin.id).count ]).to eq([ 0, 0, 0 ])
  end

  it "refuses to take over a shop with the same name and another owner" do
    load
    edit("comercios.csv") { |text| text.sub("0412-0000001", "0412-0000009") }

    expect(load.errors.sole).to include("otro dueño")
  end

  it "completes a shop that signed up on the web" do
    registration = create(:merchant_registration_request, business_name: "Ejemplo Arepas",
                                                          user: create(:user, phone_number: "4120000001"))
    Organizations::ApproveMerchantRegistration.call(registration: registration, approved_by: admin)

    expect(load.errors).to be_empty
    expect(Branch.sole).to have_attributes(needs_geolocation: false, preparation_time_minutes: 25)
  end
end
