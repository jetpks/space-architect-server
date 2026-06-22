# frozen_string_literal: true

module Architect
  module Actions
    module Runs
      class Stream < Architect::Action
        include Architect::Deps["repos.runs_repo"]

        def handle(req, res)
          run = runs_repo.by_pk(req.params[:id].to_i)
          halt_not_found(res) unless run

          unless run.visible_to?(current_user(req))
            res.content_type = JSON_CONTENT_TYPE
            halt 403, JSON.generate(error: "Not authorized.")
          end

          res.status = 200
          res.content_type = "text/plain; charset=utf-8"
          res.body = "stream placeholder for run #{run.id}"
        end
      end
    end
  end
end
