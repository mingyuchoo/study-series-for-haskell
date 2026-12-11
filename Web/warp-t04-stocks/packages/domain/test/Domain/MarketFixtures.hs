{-# LANGUAGE OverloadedStrings #-}

module Domain.MarketFixtures
  ( baselineStock
  , hasFullBook
  , runSteps
  , tradeIdsDescend
  ) where

import Data.Map.Strict qualified as Map
import Data.Text qualified as T

import Domain.Market.Simulation (MarketState, baselineStocks, stepMarket)
import Domain.Market.Types
  ( BookLevel (..)
  , OrderBook (..)
  , Stock
  , TickDelta (..)
  , Trade (..)
  , bookLevels
  )

runSteps :: Int -> MarketState -> (MarketState, [TickDelta])
runSteps n st0 = go n st0 []
  where
    go k st acc
      | k <= 0 = (st, reverse acc)
      | otherwise =
          let (st1, delta) = stepMarket st
           in go (k - 1) st1 (delta : acc)

baselineStock :: T.Text -> Stock
baselineStock code =
  case Map.lookup code baselineStocks of
    Just stock -> stock
    Nothing -> error ("missing baseline stock " <> T.unpack code)

hasFullBook :: OrderBook -> Bool
hasFullBook book =
  case (bookBids book, bookAsks book) of
    (bestBid : _, bestAsk : _) ->
      length (bookBids book) == bookLevels
        && length (bookAsks book) == bookLevels
        && levelPrice bestBid < levelPrice bestAsk
    _ -> False

tradeIdsDescend :: TickDelta -> Bool
tradeIdsDescend delta =
  and (zipWith (>) ids (drop 1 ids))
  where
    ids = map tradeId (deltaNewTrades delta)
