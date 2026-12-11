module Infrastructure.Market.SessionEngine
  ( SessionCommand (..)
  , SessionRegistry
  , TabSession (..)
  , createSessionRegistry
  , lookupStockHistory
  , sendSessionCommand
  , withTabSession
  ) where

import Control.Concurrent.STM
  ( TQueue
  , TVar
  , atomically
  , modifyTVar'
  , newTQueueIO
  , newTVarIO
  , readTVar
  , writeTQueue
  )
import Control.Exception (bracket)

import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUIDv4
import Data.Word (Word32)

import Domain.MarketTypes (Stock)
import Domain.Simulation (MarketState (..), initialMarket)

import System.Random (randomIO)

data SessionCommand
  = CmdFocus !(Maybe T.Text)
  | CmdSetRunning !Bool
  deriving (Eq, Show)

data TabSession = TabSession
  { tabSessionId :: !T.Text
  , tabCommandQueue :: !(TQueue SessionCommand)
  , tabStateVar :: !(TVar MarketState)
  }

newtype SessionRegistry = SessionRegistry (TVar (Map.Map T.Text TabSession))

createSessionRegistry :: IO SessionRegistry
createSessionRegistry = SessionRegistry <$> newTVarIO Map.empty

withTabSession :: SessionRegistry -> Maybe T.Text -> (TabSession -> IO a) -> IO a
withTabSession (SessionRegistry regVar) mInitialFocus =
  bracket acquire release
  where
    acquire = do
      sid <- UUID.toText <$> UUIDv4.nextRandom
      seed <- randomIO :: IO Word32
      let initState = initialMarket seed mInitialFocus
      cmdQ <- newTQueueIO
      stVar <- newTVarIO initState
      let sess =
            TabSession
              { tabSessionId = sid
              , tabCommandQueue = cmdQ
              , tabStateVar = stVar
              }
      atomically $ modifyTVar' regVar (Map.insert sid sess)
      pure sess

    release sess =
      atomically $ modifyTVar' regVar (Map.delete (tabSessionId sess))

sendSessionCommand :: SessionRegistry -> T.Text -> SessionCommand -> IO Bool
sendSessionCommand (SessionRegistry regVar) sid cmd =
  atomically $ do
    sessions <- readTVar regVar
    case Map.lookup sid sessions of
      Nothing -> pure False
      Just sess -> do
        writeTQueue (tabCommandQueue sess) cmd
        pure True

lookupStockHistory :: SessionRegistry -> Maybe T.Text -> T.Text -> IO (Maybe Stock)
lookupStockHistory (SessionRegistry regVar) mSid code = do
  let upperCode = T.toUpper (T.strip code)
  atomically $ do
    sessions <- readTVar regVar
    case mSid >>= (`Map.lookup` sessions) of
      Just sess -> do
        st <- readTVar (tabStateVar sess)
        pure (Map.lookup upperCode (marketStocks st))
      Nothing -> do
        let fallback = initialMarket 17 Nothing
        pure (Map.lookup upperCode (marketStocks fallback))
