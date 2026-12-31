module Orders
  # The customer's client only *hides* branches that are paused or out of
  # range; this is what actually enforces it. Checked when quoting and again
  # when placing, since a branch can pause during the quote's lifetime.
  class EnsureBranchCanServe
    def self.call(branch:, address:)
      if !branch.active? || branch.paused?
        raise ConflictError.new("this branch is not taking orders right now", code: "branch_unavailable")
      end

      covered = Geography::CheckCoverage.call(longitude: address.location.x, latitude: address.location.y)
        .exists?(branch_id: branch.id)
      return if covered

      raise ConflictError.new("this branch does not deliver to that address", code: "address_not_covered")
    end
  end
end
