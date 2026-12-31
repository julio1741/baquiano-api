module Orders
  # Section 8 of the spec: "Timeout de aceptación del comercio". If a
  # merchant hasn't accepted (or rejected) an order within TIMEOUT, cancel
  # it automatically so the customer isn't left waiting indefinitely.
  # Idempotent and safe to run concurrently/repeatedly: if an order was
  # already moved on by the time this runs (accepted, rejected, or
  # cancelled by the customer), TransitionOrder's own invalid_transition
  # check rejects the stale attempt and this job just skips it.
  class AutoCancelUnacceptedOrdersJob < ApplicationJob
    queue_as :maintenance

    TIMEOUT = 15.minutes
    REASON = "merchant_acceptance_timeout"

    # Counted from when the merchant could first see the order, not from
    # placed_at: a Pago Móvil order may wait longer than TIMEOUT for its
    # payment to be verified, and would be cancelled the moment it was.
    WAITING_SINCE = <<~SQL.squish
      COALESCE((SELECT MAX(occurred_at) FROM order_status_histories
                WHERE order_id = orders.id AND to_status = 'merchant_pending'), orders.placed_at)
    SQL

    def perform
      Order.where(current_status: "merchant_pending").where("#{WAITING_SINCE} < ?", TIMEOUT.ago).find_each do |order|
        ActiveRecord::Base.transaction do
          Orders::TransitionOrder.call(order: order, to_status: "cancelled", actor_type: "system", reason_code: REASON)
          Payments::RefundUnfulfilledOrder.call(order: order, requested_by: order.customer.user, reason_code: REASON)
        end
      rescue ConflictError
        next
      end
    end
  end
end
