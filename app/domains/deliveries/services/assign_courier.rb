module Deliveries
  # Manual dispatch. Until the food is picked up, an operator can hand the
  # delivery to someone else (they didn't answer, their motorbike broke down).
  class AssignCourier
    REASSIGNABLE_STATUSES = %w[assigned accepted at_merchant].freeze
    CARRYING_STATUSES = %w[assigned accepted at_merchant picked_up en_route at_customer].freeze

    def self.call(...) = new(...).call

    def initialize(delivery:, courier:)
      @delivery = delivery
      @order = delivery.order
      @courier = courier
    end

    def call
      unless @courier.active? && @courier.approval_status_approved?
        raise ConflictError.new("this courier cannot take deliveries", code: "courier_unavailable")
      end

      # Locking the courier serializes two operators handing them cash orders.
      @courier.with_lock do
        ensure_can_collect_cash! if @order.payment_method == "cash"
        @delivery.with_lock { assign! }
      end
      @delivery
    end

    private

    def assign!
      reassigning = REASSIGNABLE_STATUSES.include?(@delivery.status)
      return if reassigning && @delivery.courier_id == @courier.id

      if @delivery.status_assigned?
        @delivery.update!(courier: @courier, assigned_at: Time.current)
        return
      end

      Deliveries::TransitionDelivery.call(
        delivery: @delivery, to_status: "assigned", actor_type: "system",
        extra_attrs: { courier_id: @courier.id, accepted_at: nil, arrived_at_merchant_at: nil }
      )
      Orders::TransitionOrder.call(order: @order, to_status: "courier_search", actor_type: "system") if reassigning
    end

    # Cash::CollectCashPayment enforces the same rules, but by then the
    # courier is already at the customer's door.
    def ensure_can_collect_cash!
      raise ConflictError.new("this courier is not enabled to collect cash", code: "cash_not_enabled") unless @courier.cash_enabled

      balance = @courier.cash_balances.find_by(currency: @order.currency)
      limit = balance ? balance.exposure_limit : @courier.maximum_cash_exposure.to_i
      projected = balance&.amount_held.to_i + cash_still_to_collect + @order.total_amount
      return if projected <= limit && !balance&.blocked_for_cash_orders

      raise ConflictError.new("this would exceed the courier's cash limit", code: "cash_limit_exceeded")
    end

    def cash_still_to_collect
      Order.joins(:delivery, :payment_intent)
        .where(deliveries: { courier_id: @courier.id, status: CARRYING_STATUSES })
        .where(payment_method: "cash", currency: @order.currency, payment_intents: { status: "created" })
        .where.not(id: @order.id).sum(:total_amount)
    end
  end
end
