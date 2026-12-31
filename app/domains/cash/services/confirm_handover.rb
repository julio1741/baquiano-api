module Cash
  class ConfirmHandover
    def self.call(...) = new(...).call

    def initialize(handover:)
      @handover = handover
    end

    def call
      ActiveRecord::Base.transaction do
        @handover.lock!
        raise ConflictError.new("this handover is not pending", code: "not_pending") unless @handover.pending?

        balance = CashBalance.lock.find_by!(courier: @handover.courier, currency: @handover.currency)
        if @handover.amount > balance.amount_held
          raise ValidationError.new("handover amount exceeds cash currently held", code: "handover_amount_too_high")
        end

        @handover.update!(status: "confirmed", confirmed_at: Time.current)
        balance.update!(amount_held: balance.amount_held - @handover.amount, calculated_at: Time.current)
      end
      @handover
    end
  end
end
