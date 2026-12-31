require "rails_helper"

RSpec.describe "config/schedule.yml" do # rubocop:disable RSpec/DescribeClass
  it "only names real jobs, with valid times" do
    YAML.load_file(Rails.root.join("config/schedule.yml")).each do |name, entry|
      expect(entry["class"].constantize).to be < ApplicationJob, name
      expect(Fugit.parse_cron(entry["cron"])).to be_present, name
    end
  end
end
