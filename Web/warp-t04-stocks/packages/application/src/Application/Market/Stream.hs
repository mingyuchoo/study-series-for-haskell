module Application.Market.Stream
  ( Stream (..)
  , StreamFrame (..)
  , StreamInput (..)
  , StreamView (..)
  , openStream
  , stepStream
  ) where

import Application.Market.Roles (FeedEvent (..), ViewerSignal (..))

import Data.Text qualified as T

import Domain.Market.Event (MarketEvent (..))
import Domain.Market.Simulation (MarketState (..), knownStockCode)
import Domain.Market.Types (MarketActivity, SessionClose, TickDelta (..))

data StreamFrame
  = HelloFrame !T.Text !Int
  | TickFrame !Double !(Maybe T.Text) !TickDelta
  | SessionFrame !SessionClose !Int
  | ActivityFrame !MarketActivity
  | ResyncFrame !Int
  | UnavailableFrame
  deriving stock (Eq, Show)

data StreamView = StreamView
  { viewFocus :: !(Maybe T.Text)
  , viewMarket :: !MarketState
  , viewTickMs :: !Double
  }
  deriving stock (Show)

data Stream
  = Connecting !T.Text !(Maybe T.Text)
  | Streaming !StreamView
  | Ended
  deriving stock (Show)

data StreamInput
  = SnapshotLoaded !(Maybe MarketState)
  | SignalReceived !ViewerSignal
  deriving stock (Show)

openStream :: T.Text -> Maybe T.Text -> Stream
openStream = Connecting

stepStream :: Stream -> StreamInput -> (Stream, [StreamFrame])
stepStream (Connecting _ _) (SnapshotLoaded Nothing) = (Ended, [UnavailableFrame])
stepStream (Connecting viewer focus) (SnapshotLoaded (Just market)) =
  ( Streaming
      StreamView
        { viewFocus = knownStockCode market focus
        , viewMarket = market
        , viewTickMs = 0.0
        }
  , [HelloFrame viewer (marketTicks market)]
  )
stepStream (Streaming view) (SignalReceived signal) = onSignal view signal
stepStream stream _ = (stream, [])

onSignal :: StreamView -> ViewerSignal -> (Stream, [StreamFrame])
onSignal view signal =
  case signal of
    SignalClosed -> (Ended, [UnavailableFrame])
    SignalEvent (TickCostMeasured tickMs) -> (Streaming view {viewTickMs = tickMs}, [])
    SignalEvent (MarketEventPublished event) -> onMarketEvent view event
    SignalFocus code -> (Streaming view {viewFocus = knownStockCode (viewMarket view) code}, [])
    SignalResync market _ -> resync view market

onMarketEvent :: StreamView -> MarketEvent -> (Stream, [StreamFrame])
onMarketEvent view event =
  case event of
    MarketAdvanced market delta ->
      ( Streaming view {viewMarket = market}
      , TickFrame (viewTickMs view) (viewFocus view) delta
          : [SessionFrame closed (marketSessionNo market) | Just closed <- [deltaSessionClose delta]]
      )
    MarketActivityChanged activity -> (Streaming view, [ActivityFrame activity])
    MarketBooted market _ -> resync view market

resync :: StreamView -> MarketState -> (Stream, [StreamFrame])
resync view market = (Streaming view {viewMarket = market}, [ResyncFrame (marketTicks market)])
