module Api
  module V1
    module Admin
      # Read/assign only — the delivery lifecycle itself (accept, arrive,
      # pick up, deliver) is always courier-driven, see
      # Api::V1::Courier::DeliveriesController.
      class DeliveriesController < Api::V1::BaseController
        include Authenticatable
        include Api::V1::Admin::OrderContext

        def index
          authorize Delivery.new, :show?
          deliveries = Delivery.all
          deliveries = deliveries.where(status: params[:status].split(",")) if params[:status].present?
          deliveries = deliveries.includes(:courier, order: ORDER_CONTEXT_INCLUDES).order(created_at: :asc)
          render json: deliveries.map { |delivery| delivery_body(delivery) }
        end

        def show
          delivery = Delivery.find(params[:id])
          authorize delivery, :show?
          render json: delivery_body(delivery)
        end

        def assign
          delivery = Delivery.find(params[:id])
          authorize delivery, :assign?
          courier = ::Courier.find(params[:courier_id])
          Deliveries::AssignCourier.call(delivery: delivery, courier: courier)
          Audit::RecordEvent.call(
            action: "delivery.assigned", resource_type: "Delivery", resource_id: delivery.id,
            organization: delivery.order.organization, metadata: { courier_id: courier.id }, request: request
          )
          render json: delivery_body(delivery.reload)
        end

        private

        def delivery_body(delivery)
          {
            id: delivery.id, order_id: delivery.order_id, branch_id: delivery.branch_id,
            courier_id: delivery.courier_id, status: delivery.status, assigned_at: delivery.assigned_at,
            accepted_at: delivery.accepted_at, delivered_at: delivery.delivered_at,
            failed_at: delivery.failed_at, failure_reason: delivery.failure_reason,
            created_at: delivery.created_at, order: order_context(delivery.order)
          }
        end
      end
    end
  end
end
