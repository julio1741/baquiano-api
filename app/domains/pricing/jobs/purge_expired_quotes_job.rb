module Pricing
  # Section 8 of the spec: "Expiración de cotizaciones". Quotes have no
  # status column (only expires_at/consumed_at — see Quote#expired?), so
  # there's no state to flip; this is retention hygiene, purging old
  # consumed-or-expired quotes outright, same pattern as
  # Identity::PurgeExpiredOtpChallengesJob. Quotes that became an order stay:
  # the order references them.
  class PurgeExpiredQuotesJob < ApplicationJob
    queue_as :maintenance

    RETENTION = 7.days

    def perform
      Quote.where(expires_at: ...RETENTION.ago)
        .where("NOT EXISTS (SELECT 1 FROM orders WHERE orders.quote_id = quotes.id)").delete_all
    end
  end
end
