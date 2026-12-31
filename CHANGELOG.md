# Changelog

## [0.4.0] - 2026-12-31

### Added

- `Matriarch.campaign` makes a campaign in the hub, or changes its facts. The same campaign with the same facts sends one call a day.
- `Matriarch.email_result` sends what happened with one email: sent, delivered, bounced, complained, unsubscribed, opened or clicked. It names the customer by the `external_id`, and never by the address.
- `Matriarch.email_totals` sends the totals of a campaign, for a sender that does not know the people.

The other calls, the settings and the jobs do not change. A hub that does not know the new calls refuses them, and the refusal goes to `Rails.error`.

## [0.3.0] - 2026-12-29

### Added

- The optional setting `config.on_tw_id`: a block that gets the customer and the `tw_id`, the TechWright id of the person, from each answer of the hub to a sync that has it. The full sync calls it too. A fault in the block goes to `Rails.error` and stops nothing. With no block, or with a hub that does not send the field, nothing changes.

## [0.2.0] - 2026-12-28

### Added

- The optional setting `config.on_email_state`: a block that gets the customer and the email state that the hub answers to a sync, when the state is not `ok`. The full sync calls it too. A fault in the block goes to `Rails.error` and stops nothing. With no block, or with a hub that does not send the state, nothing changes.

## [0.1.0] - 2026-12-27

### Added

- First release: `Matriarch.sync`, `delete`, `track`, `alert` and `resolve`, the snapshot class, `Matriarch::FullSyncJob`, the generator `matriarch:install`, and the commands `matriarch:check` and `matriarch:preview`.
