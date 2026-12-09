# frozen_string_literal: true

# The four scenarios.
class BenchController < RageController::API
  def hello
    render plain: "Hello, World!"
  end

  def items
    render json: ReferenceApp.items(Integer(params[:seed]))
  end

  def slow
    render json: ReferenceApp.delayed(params[:id])
  end

  def route
    render plain: ReferenceApp.route_body(request.env["PATH_INFO"], params[:p1], params[:p2], params[:p3], params[:p4])
  end
end
