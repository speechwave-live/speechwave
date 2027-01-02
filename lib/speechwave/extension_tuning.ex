defmodule Speechwave.ExtensionTuning do
  @moduledoc """
  Tuning constants for the Chrome extension's Reaction overlay rendering,
  delivered to the extension via the reactions channel join reply instead
  of being hardcoded in the extension itself. Change these values and
  redeploy (or, locally, let the code reloader pick up the change) to
  adjust Reaction overlay/animation behavior without a new extension version.

  Extensions that support Polls also get `votes_interval_ms`, which comes from
  `Speechwave.ReactionBatcher.tick_ms/0` so that it always matches the batches.

  Deliberately a plain module, not a database-backed config with an admin
  UI — see docs/specs/2026-07-27-overlay-size-and-remote-config-design.md
  for why that was considered and rejected.
  """

  def current do
    %{
      default_reaction_overlay_size_percent: 20,
      min_reaction_overlay_size_percent: 10,
      reaction_overlay_margin_px: 8,
      emoji_font_size_ratio: 0.14,
      fireworks_font_size_ratio: 0.12,
      fireworks_center_x_ratio: 0.5,
      fireworks_center_y_ratio: 0.5,
      fireworks_spread_min_ratio: 0.375,
      fireworks_spread_range_ratio: 0.25,
      emoji_rise_ratio: 0.3
    }
  end
end
