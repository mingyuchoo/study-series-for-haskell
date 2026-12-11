module Infrastructure.Market.MarketViewing
  ( marketViewingFor
  ) where

import Application.Market.Roles (MarketViewing (..))

import Infrastructure.Market.MarketBroadcast (MarketBroadcast, requestFocus, withViewer)
import Infrastructure.Market.MarketSupervisor (MarketSupervisor, withActiveMarket)

marketViewingFor :: MarketSupervisor -> MarketBroadcast -> MarketViewing
marketViewingFor supervisor broadcast =
  MarketViewing
    { watchMarket = \marketId focus useViewer ->
        withActiveMarket supervisor marketId (withViewer broadcast marketId focus useViewer)
    , refocusViewer = requestFocus broadcast
    }
