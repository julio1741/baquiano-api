require "rails_helper"

RSpec.describe Identity::DeliverOtpJob do
  it "keeps the login code out of the job logs" do
    expect(described_class.log_arguments).to be(false)
  end
end
