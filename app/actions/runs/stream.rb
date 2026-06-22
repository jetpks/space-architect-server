# frozen_string_literal: true

module Architect
  module Actions
    module Runs
      class Stream < Architect::Action
        include Architect::Deps["repos.runs_repo", "redis"]

        def handle(req, res)
          run = runs_repo.by_pk(req.params[:id].to_i)
          halt_not_found(res) unless run

          user = current_user(req)
          unless user
            res.content_type = JSON_CONTENT_TYPE
            halt 401, JSON.generate(error: "Sign in required.")
          end

          unless run.visible_to?(user)
            res.content_type = JSON_CONTENT_TYPE
            halt 403, JSON.generate(error: "Not authorized.")
          end

          res.status = 200
          res.headers["content-type"] = "text/event-stream"
          res.headers["cache-control"] = "no-cache"
          res.headers["x-accel-buffering"] = "no"

          last_event_id = req.get_header("HTTP_LAST_EVENT_ID")
          fanout = Architect::Runs::StreamFanout.for(run.id, redis)

          body = proc do |stream|
            queue = fanout.subscribe
            last_id = nil
            error = nil

            begin
              key = Architect::Runs::StreamKey.for(run.id)
              start_id = last_event_id ? "(#{last_event_id}" : "-"
              entries = redis.xrange(key, start_id, "+")
              done = false
              entries&.each do |entry_id, fields|
                last_id = entry_id
                stream << sse_format(entry_id, fields)
                type_idx = fields.index("type")
                if type_idx && fields[type_idx + 1] == "run_complete"
                  done = true
                  break
                end
              end

              unless done
                loop do
                  item = queue.pop(timeout: Architect::Runs::StreamFanout::HEARTBEAT_SECONDS)
                  if item.nil?
                    stream << ": ping\n\n"
                    next
                  end

                  entry_id, fields = item
                  next if last_id && entry_id <= last_id

                  last_id = entry_id
                  stream << sse_format(entry_id, fields)

                  type_idx = fields.index("type")
                  break if type_idx && fields[type_idx + 1] == "run_complete"
                end
              end
            rescue => error
            ensure
              fanout.unsubscribe(queue)
              stream.close(error)
            end
          end

          res.instance_variable_set(:@body, body)
        end

        private

        def sse_format(entry_id, fields)
          data_idx = fields.index("data")
          data = data_idx ? fields[data_idx + 1] : "{}"
          "id: #{entry_id}\ndata: #{data}\n\n"
        end
      end
    end
  end
end
