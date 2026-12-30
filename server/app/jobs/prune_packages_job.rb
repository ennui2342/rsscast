class PrunePackagesJob < ApplicationJob
  def perform = PackageStore.prune!
end
