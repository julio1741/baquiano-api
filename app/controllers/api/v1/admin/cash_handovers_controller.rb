module Api
  module V1
    module Admin
      class CashHandoversController < Api::V1::BaseController
        include Authenticatable

        LIST_LIMIT = 50

        def index
          authorize CashHandover.new, :show?
          handovers = CashHandover.all
          handovers = handovers.where(status: params[:status]) if params[:status].present?
          render json: handovers.includes(:received_by_user, courier: :user).order(created_at: :desc).limit(LIST_LIMIT).map { |h| handover_body(h) }
        end

        def create
          courier = ::Courier.find(params[:courier_id])
          authorize courier.cash_handovers.build, :confirm?
          handover = Cash::ReceiveFromCourier.call(
            courier: courier, received_by: current_user, amount: params[:amount],
            idempotency_key: params.require(:idempotency_key)
          )
          Audit::RecordEvent.call(
            action: "cash_handover.received", resource_type: "CashHandover", resource_id: handover.id,
            metadata: { courier_id: courier.id, amount: handover.amount, currency: handover.currency },
            request: request
          )
          render json: handover_body(handover), status: :created
        end

        def confirm
          handover = CashHandover.find(params[:id])
          authorize handover, :confirm?
          Cash::ConfirmHandover.call(handover: handover)
          render json: handover_body(handover.reload)
        end

        private

        def handover_body(handover)
          {
            id: handover.id, courier_id: handover.courier_id, courier_name: full_name(handover.courier.user),
            received_by_name: full_name(handover.received_by_user), amount: handover.amount, currency: handover.currency,
            status: handover.status, handed_over_at: handover.handed_over_at, confirmed_at: handover.confirmed_at
          }
        end

        def full_name(user) = "#{user.first_name} #{user.last_name}"
      end
    end
  end
end
