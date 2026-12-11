{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketSpec
  ( spec
  ) where

import Adapters.Sqlite.Fixtures (insertUser, withArchive, withDatabase)
import Adapters.Sqlite.MarketReader (sqliteMarketReader)

import Application.Market.Roles (MarketArchive (..), MarketReader (..), SaveOutcome (..))

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (SomeException, bracket, try)
import Control.Monad (when)

import Data.Foldable (toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set

import Database.SQLite.Simple (Only (..), execute, execute_, query_)

import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Query
  ( CandleQuery (..)
  , FocusView (..)
  , MarketSnapshot (..)
  , SessionSummary (..)
  , StockHistory (..)
  )
import Domain.Market.Record
  ( PulseRecord (..)
  , StoredMarket (..)
  , toStoredMarket
  , toWriteBatch
  )
import Domain.Market.Simulation
  ( MarketState (..)
  , initialMarket
  , listOrderedStocks
  , stepMarket
  )
import Domain.Market.Types
  ( MarketActivity (..)
  , MarketId (..)
  , Stock (..)
  , StockMicro (..)
  , Trade (..)
  , closeSeconds
  )
import Domain.SharedKernel (UserId (..))

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , closeDatabase
  , initializeDatabase
  , withReadConnection
  , withWriteConnection
  )
import Infrastructure.Database.Footprint (DatabaseFootprint (..), measureFootprint)
import Infrastructure.Database.GroupCommitWriter (submitWrite, withGroupCommitWriter)

import System.Directory (doesFileExist, getTemporaryDirectory, removeFile)
import System.FilePath ((</>))

import Test.Hspec

persistSteps :: MarketArchive -> MarketId -> Int -> MarketState -> IO MarketState
persistSteps archive marketId n st
  | n <= 0 = pure st
  | otherwise = do
      let (next, delta) = stepMarket st
      saveBatch archive (toWriteBatch marketId next delta) `shouldReturn` BatchSaved
      persistSteps archive marketId (n - 1) next

concurrently :: [IO a] -> IO [Either SomeException a]
concurrently actions = do
  slots <- traverse start actions
  traverse takeMVar slots
  where
    start action = do
      slot <- newEmptyMVar
      _ <- forkIO (try action >>= putMVar slot)
      pure slot

withQueriedMarket
  :: Int -> MarketState -> (MarketReader -> MarketId -> MarketState -> IO a) -> IO a
withQueriedMarket steps st0 action =
  withArchive $ \db archive -> do
    marketId <- createMarket archive Guest (toStoredMarket Running st0)
    st <- persistSteps archive marketId steps st0
    action (sqliteMarketReader db) marketId st

expectJust :: String -> Maybe a -> IO a
expectJust what = maybe (expectationFailure ("missing " <> what) >> fail what) pure

removeIfExists :: FilePath -> IO ()
removeIfExists path = doesFileExist path >>= (`when` removeFile path)

spec :: Spec
spec = do
  describe "Adapters.Sqlite.MarketArchive" $ do
    it "creates one market per owner and finds it again" $ do
      withArchive $ \db archive -> do
        userId <- insertUser db "alice"
        let stored = toStoredMarket Running (initialMarket 1)
        guestId <- createMarket archive Guest stored
        ownedId <- createMarket archive (OwnedBy userId) stored
        ownedAgain <- createMarket archive (OwnedBy userId) stored
        guestAgain <- createMarket archive Guest stored
        ownedId `shouldNotBe` guestId
        ownedAgain `shouldBe` ownedId
        guestAgain `shouldBe` guestId
        findMarket archive (OwnedBy userId) `shouldReturn` Just ownedId
        findMarket archive Guest `shouldReturn` Just guestId
        findMarket archive (OwnedBy (UserId (userIdNumber userId + 1))) `shouldReturn` Nothing

    it "round-trips a freshly seeded market" $ do
      withArchive $ \_ archive -> do
        let stored = toStoredMarket Running (initialMarket 5)
        marketId <- createMarket archive Guest stored
        loadMarket archive marketId `shouldReturn` Just stored

    it "reloads exactly what the live market had at a pulse tick" $ do
      withArchive $ \_ archive -> do
        let st0 = initialMarket 9
        marketId <- createMarket archive Guest (toStoredMarket Running st0)
        st40 <- persistSteps archive marketId 40 st0
        loadMarket archive marketId `shouldReturn` Just (toStoredMarket Running st40)

    it "persists the session close and reopens the next session" $ do
      withArchive $ \db archive -> do
        let st0 = (initialMarket 31) {marketClock = closeSeconds - 2}
        marketId <- createMarket archive Guest (toStoredMarket Paused st0)
        st2 <- persistSteps archive marketId 2 st0
        marketSessionNo st2 `shouldBe` 2
        loadMarket archive marketId `shouldReturn` Just (toStoredMarket Paused st2)
        sessions <-
          withReadConnection db $ \conn ->
            query_
              conn
              "SELECT session_no, closed_at IS NOT NULL FROM market_sessions ORDER BY session_no"
              :: IO [(Int, Bool)]
        sessions `shouldBe` [(1, True), (2, False)]
        dailyCount <-
          withReadConnection db $ \conn ->
            query_ conn "SELECT COUNT(*) FROM candles_daily WHERE day_index = 121" :: IO [Only Int]
        dailyCount `shouldBe` [Only 22]

    it "keeps markets isolated from each other" $ do
      withArchive $ \db archive -> do
        userId <- insertUser db "bob"
        let storedB = toStoredMarket Running (initialMarket 2)
        marketA <- createMarket archive Guest (toStoredMarket Running (initialMarket 1))
        marketB <- createMarket archive (OwnedBy userId) storedB
        _ <- persistSteps archive marketA 25 (initialMarket 1)
        loadMarket archive marketB `shouldReturn` Just storedB

    it "saves the running flag" $ do
      withArchive $ \_ archive -> do
        let stored = toStoredMarket Running (initialMarket 4)
        marketId <- createMarket archive Guest stored
        saveActivity archive marketId Paused
        fmap storedActivity <$> loadMarket archive marketId `shouldReturn` Just Paused

    it "deletes a user's market data together with the user" $ do
      withArchive $ \db archive -> do
        userId <- insertUser db "carol"
        marketId <-
          createMarket archive (OwnedBy userId) (toStoredMarket Running (initialMarket 3))
        _ <- persistSteps archive marketId 20 (initialMarket 3)
        withWriteConnection db $ \conn -> execute conn "DELETE FROM users WHERE id = ?" (Only (userIdNumber userId))
        findMarket archive (OwnedBy userId) `shouldReturn` Nothing
        remaining <-
          withReadConnection db $ \conn ->
            query_
              conn
              "SELECT (SELECT COUNT(*) FROM quotes) + (SELECT COUNT(*) FROM trades) \
              \+ (SELECT COUNT(*) FROM candles_minute) + (SELECT COUNT(*) FROM sector_means)"
              :: IO [Only Int]
        remaining `shouldBe` [Only 0]

  describe "GroupCommitWriter" $ do
    it "commits concurrent writes and fails only the broken one" $ do
      withDatabase $ \db ->
        withGroupCommitWriter db 8 $ \writer -> do
          withWriteConnection db $ \conn ->
            execute_ conn "CREATE TABLE gc_probe (id INTEGER PRIMARY KEY)"
          let insertProbe n conn = execute conn "INSERT INTO gc_probe (id) VALUES (?)" (Only n)
              brokenWrite conn = execute_ conn "INSERT INTO missing_table VALUES (1)"
          outcomes <-
            concurrently
              ( map (submitWrite writer . insertProbe) [1 .. 30 :: Int]
                  <> [submitWrite writer brokenWrite]
              )
          length [() | Right () <- outcomes] `shouldBe` 30
          length [() | Left _ <- outcomes] `shouldBe` 1
          withReadConnection db (`query_` "SELECT COUNT(*) FROM gc_probe")
            `shouldReturn` [Only (30 :: Int)]

    it "returns the action's result to the caller" $ do
      withDatabase $ \db ->
        withGroupCommitWriter db 8 $ \writer ->
          submitWrite writer (\conn -> query_ conn "SELECT 41 + 1" :: IO [Only Int])
            `shouldReturn` [Only 42]

    it "reports a batch for a deleted market as missing and writes nothing" $ do
      withArchive $ \db archive -> do
        let st0 = initialMarket 4
        marketId <- createMarket archive Guest (toStoredMarket Running st0)
        withWriteConnection db $ \conn -> execute_ conn "DELETE FROM markets"
        let (next, delta) = stepMarket st0
        saveBatch archive (toWriteBatch marketId next delta) `shouldReturn` MarketMissing
        loadMarket archive marketId `shouldReturn` Nothing

  describe "Adapters.Sqlite.MarketReader" $ do
    it "serves the persisted market as a snapshot" $ do
      withQueriedMarket 40 (initialMarket 9) $ \reader marketId st -> do
        snap <- expectJust "snapshot" =<< readSnapshot reader marketId
        snapshotTicks snap `shouldBe` 40
        snapshotSessionNo snap `shouldBe` 1
        snapshotActivity snap `shouldBe` Running
        snapshotComposite snap `shouldBe` marketComposite st
        snapshotStocks snap `shouldBe` listOrderedStocks st

    it "serves stock history and candle ranges from SQLite" $ do
      withQueriedMarket 40 (initialMarket 9) $ \reader marketId st -> do
        stock <- expectJust "stock" (Map.lookup "LUMO" (marketStocks st))
        history <- expectJust "history" =<< readStockHistory reader marketId "LUMO"
        historyDays history `shouldBe` stockDays stock
        historyMinutes history `shouldBe` toList (stockMinutes stock)
        length (historyDays history) `shouldBe` 120
        readCandles reader marketId "LUMO" (DailyQuery 0 5)
          `shouldReturn` Just (drop 115 (stockDays stock))
        readCandles reader marketId "LUMO" (DailyQuery 120 10) `shouldReturn` Just []
        readCandles reader marketId "LUMO" (MinuteQuery Nothing 400)
          `shouldReturn` Just (toList (stockMinutes stock))

    it "pages trades newest first with a cursor" $ do
      withQueriedMarket 40 (initialMarket 9) $ \reader marketId _ -> do
        firstPage <- expectJust "trades" =<< readTrades reader marketId "LUMO" Nothing 5
        length firstPage `shouldBe` 5
        let ids = map tradeId firstPage
        ids `shouldBe` reverse (Set.toAscList (Set.fromList ids))
        nextPage <- expectJust "trades" =<< readTrades reader marketId "LUMO" (Just (last ids)) 5
        nextPage `shouldSatisfy` all ((< last ids) . tradeId)

    it "serves the focus view saved at the last pulse" $ do
      withQueriedMarket 40 (initialMarket 9) $ \reader marketId st -> do
        micro <- expectJust "micro" (Map.lookup "LUMO" (marketMicro st))
        view <- expectJust "focus" =<< readFocus reader marketId "LUMO"
        focusBook view `shouldBe` Just (microBook micro)
        focusFlow view `shouldBe` Just (microFlow micro)
        focusTrades view `shouldBe` microTrades micro

    it "serves pulses oldest first with their sector means" $ do
      withQueriedMarket 40 (initialMarket 9) $ \reader marketId st -> do
        pulses <- expectJust "pulses" =<< readPulses reader marketId Nothing 300
        map pulseRecordNo pulses `shouldBe` [1, 2]
        map (length . pulseRecordSectors) pulses `shouldBe` [6, 6]
        map pulseRecordComposite (drop 1 pulses) `shouldBe` [marketComposite st]
        fmap (map pulseRecordNo) <$> readPulses reader marketId Nothing 1 `shouldReturn` Just [2]

    it "answers Nothing for unknown markets and stocks" $ do
      withQueriedMarket 1 (initialMarket 9) $ \reader marketId _ -> do
        readSnapshot reader (MarketId 999) >>= (`shouldSatisfy` null)
        readStockHistory reader marketId "ZZZZ" >>= (`shouldSatisfy` null)
        readFocus reader marketId "ZZZZ" >>= (`shouldSatisfy` null)
        readTrades reader marketId "ZZZZ" Nothing 5 >>= (`shouldSatisfy` null)

    it "keeps closed sessions queryable after a rollover" $ do
      let st0 = (initialMarket 31) {marketClock = closeSeconds - 2}
      withQueriedMarket 2 st0 $ \reader marketId st -> do
        sessions <- expectJust "sessions" =<< readSessions reader marketId
        map summarySessionNo sessions `shouldBe` [1, 2]
        map summaryDayIndex sessions `shouldBe` [121, 122]
        map (isJust . summaryClosedAt) sessions `shouldBe` [True, False]
        closedMinutes <-
          expectJust "minutes" =<< readCandles reader marketId "LUMO" (MinuteQuery (Just 1) 400)
        closedMinutes `shouldSatisfy` (not . null)
        stock <- expectJust "stock" (Map.lookup "LUMO" (marketStocks st))
        readCandles reader marketId "LUMO" (MinuteQuery Nothing 400)
          `shouldReturn` Just (toList (stockMinutes stock))
        readCandles reader marketId "LUMO" (DailyQuery 0 1)
          `shouldReturn` Just (drop 119 (stockDays stock))
        fmap historyDays <$> readStockHistory reader marketId "LUMO"
          `shouldReturn` Just (stockDays stock)

  describe "Footprint" $ do
    it "measures the footprint of a file database" $ do
      dir <- getTemporaryDirectory
      let path = dir </> "warp-stocks-footprint-test.db"
      removeIfExists path
      footprint <-
        bracket
          (initializeDatabase (DatabaseSettings path 2))
          closeDatabase
          (`measureFootprint` path)
      footprintFileBytes footprint `shouldSatisfy` (> 0)
      footprintWalBytes footprint `shouldSatisfy` (>= 0)
      traverse_ removeIfExists [path, path <> "-wal", path <> "-shm"]
