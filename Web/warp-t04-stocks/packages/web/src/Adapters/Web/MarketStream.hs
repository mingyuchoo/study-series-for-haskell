module Adapters.Web.MarketStream
  ( streamMarket
  ) where

import Adapters.Web.JsonCodec (encodeStreamFrame)

import Application.Market.Roles (Viewer (..))
import Application.Market.Stream
  ( Stream (..)
  , StreamFrame
  , StreamInput (..)
  , openStream
  , stepStream
  )

import Data.ByteString.Builder (Builder)
import Data.Foldable (traverse_)

streamMarket :: (Builder -> IO ()) -> IO () -> Viewer -> IO ()
streamMarket write flush viewer =
  drive (openStream (viewerId viewer) (viewerInitialFocus viewer))
  where
    drive stream =
      case stream of
        Ended -> pure ()
        Connecting _ _ -> awaitSnapshot viewer >>= advance stream . SnapshotLoaded . fmap fst
        Streaming _ -> awaitSignal viewer >>= advance stream . SignalReceived
    advance stream input = do
      let (next, frames) = stepStream stream input
      traverse_ emit frames
      drive next
    emit :: StreamFrame -> IO ()
    emit frame = write (encodeStreamFrame frame) >> flush
