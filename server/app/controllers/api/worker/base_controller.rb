class Api::Worker::BaseController < Api::BaseController
  self.roles = %i[worker]

  private

  # A run that has finished, or that a later one replaced, can't change anything.
  def running_run(id)
    run = NightRun.find(id)
    return run if run.running?
    problem(:conflict, "this run is #{run.status}")
    nil
  end

  def queue_depth
    depth, target = QueueEntry.depth, QueueEntry.target
    { depth_ms: (depth * 1000).to_i, target_ms: (target * 1000).to_i, needed_ms: ([ target - depth, 0 ].max * 1000).to_i }
  end
end
