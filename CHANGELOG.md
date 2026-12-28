# Changelog

## [0.2.0] - 2026-12-28

### Added

- The optional setting `config.on_email_state`: a block that gets the customer and the email state that the hub answers to a sync, when the state is not `ok`. The full sync calls it too. A fault in the block goes to `Rails.error` and stops nothing. With no block, or with a hub that does not send the state, nothing changes.

## [0.1.0] - 2026-12-27

### Added

- First release: `Matriarch.sync`, `delete`, `track`, `alert` and `resolve`, the snapshot class, `Matriarch::FullSyncJob`, the generator `matriarch:install`, and the commands `matriarch:check` and `matriarch:preview`.
