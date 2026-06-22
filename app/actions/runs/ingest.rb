# frozen_string_literal: true

module Architect
  module Actions
    module Runs
      class Ingest < Architect::Action
        include Architect::Deps["repos.runs_repo"]

        def handle(req, res)
          run = runs_repo.by_pk(req.params[:id].to_i)
          halt_not_found(res) unless run

          user = current_user(req)
          unless user
            res.content_type = JSON_CONTENT_TYPE
            halt 401, JSON.generate(error: "Sign in required.")
          end

          unless run.owned_by?(user)
            res.content_type = JSON_CONTENT_TYPE
            halt 403, JSON.generate(error: "Not authorized.")
          end

          runs_repo.update(run.id, status: 1, updated_at: Time.now) if run.pending?

          render_json(res, { id: run.id, status: :live }, status: 202)
        end
      end
    end
  end
end
