# Converts settings v1 (local_repo + cloud_repo) to v2 (destinations[]) when no destinations are defined.
# Shared by the engine library and the page helper so both see the same thing.
.rclone.binary = (.cloud_repo.rclone_binary // .rclone.binary)
| .rclone.config = (.cloud_repo.rclone_config // .rclone.config)
| if ((.destinations // []) | length) > 0 then .
  else .destinations = (
    [ (select(.local_repo.enabled == true) | {id:"local", name:"Local copy", role:"local", type:"folder", enabled:true,
          path:.local_repo.path, retention:.retention.local}),
      (select(.cloud_repo.enabled == true) | {id:"cloud", name:"Off-site copy", role:"offsite", type:"rclone", enabled:true,
          remote:.cloud_repo.remote, dir:.cloud_repo.dir, bandwidth_limit:.cloud_repo.bandwidth_limit,
          transactions_per_second:.cloud_repo.transactions_per_second, retention:.retention.cloud}) ] )
  end
