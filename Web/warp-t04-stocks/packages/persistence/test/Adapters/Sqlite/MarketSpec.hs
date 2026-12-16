{-# LANGUAGE OverloadedStrings #-}

module Adapters.Sqlite.MarketSpec
  ( spec
  ) where

import Adapters.Sqlite.Fixtures
  ( TestStore (..)
  , fixedClock
  , insertUser
  , withArchive
  , withDatabase
  , withMarketConnection
  )
import Adapters.Sqlite.MarketReader (sqliteMarketReader)
import Adapters.Sqlite.UserDirectory (sqliteUserDirectory)

import Application.Identity.Roles (UserDirectory (..))

import Application.Market.Roles (MarketArchive (..), MarketReader (..), SaveOutcome (..))

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (SomeException, bracket, try)
import Control.Monad (when)

import Data.Foldable (toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set

import Database.SQLite.Simple
  ( Only (..)
  , Query (..)
  , close
  , execute
  , execute_
  , open
  , query_
  )

import Domain.Market.Access (MarketOwner (..))
import Domain.Market.Query
  ( CandleQuery (..)
  , FocusView (..)
  , MarketSnapshot (..)
  , SessionSummary (..)
  , StockHistory (..)
  , stockSnapshotOf
  )
import Domain.Market.Record
  ( PulseRecord (..)
  , StoredMarket (..)
  , coalesceWriteBatches
  , toStoredMarket
  , toWriteBatch
  )
import Domain.Market.Simulation
  ( MarketState (..)
  , initialMarket
  , listOrderedStocks
  , stepMarket
  , stepMarketBatch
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

import Adapters.Sqlite.MarketArchive (sqliteMarketArchive)

import Infrastructure.Database.Connection
  ( DatabaseSettings (..)
  , DbHandle
  , closeDatabase
  , initializeDatabase
  , withReadConnection
  , withWriteConnection
  )
import Infrastructure.Database.Footprint (DatabaseFootprint (..), measureFootprint)
import Infrastructure.Database.GroupCommitWriter
  ( WriteSession (..)
  , submitWrite
  , withGroupCommitWriter
  )

import Infrastructure.Database.MarketShards
  ( MarketShards
  , ShardSettings (..)
  , closeMarketShards
  , openMarketShards
  , shardCount
  , withShardWriteConnection
  )
import Infrastructure.Database.Schema
  ( legacyMarketTablesExist
  , perMarketTables
  , sharedMarketTables
  )
import Infrastructure.Database.ShardedWriter (withShardedWriter)

import System.Directory
  ( copyFile
  , createDirectoryIfMissing
  , doesFileExist
  , getTemporaryDirectory
  , removeFile
  , removePathForcibly
  )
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
  withArchive $ \store archive -> do
    marketId <- createMarket archive Guest (toStoredMarket Running st0)
    st <- persistSteps archive marketId steps st0
    action (sqliteMarketReader (storeShards store)) marketId st

directoryOf :: TestStore -> UserDirectory
directoryOf store = sqliteUserDirectory (storeMain store) (storeShards store)

marketKeyOf :: MarketId -> Int
marketKeyOf (MarketId key) = key

expectJust :: String -> Maybe a -> IO a
expectJust what = maybe (expectationFailure ("missing " <> what) >> fail what) pure

withTempDirectory :: String -> (FilePath -> IO a) -> IO a
withTempDirectory name action = do
  base <- getTemporaryDirectory
  let dir = base </> ("warp-stocks-" <> name)
  bracket
    (removePathForcibly dir >> createDirectoryIfMissing True dir >> pure dir)
    removePathForcibly
    action

withFileStore :: FilePath -> Int -> (DbHandle -> MarketShards -> IO a) -> IO a
withFileStore path count action =
  bracket (initializeDatabase (DatabaseSettings path 1)) closeDatabase $ \db ->
    bracket
      (openMarketShards db (ShardSettings path count 1))
      closeMarketShards
      (action db)

withFileArchive :: DbHandle -> MarketShards -> (MarketArchive -> IO a) -> IO a
withFileArchive db shards action =
  withShardedWriter shards 8 $ \writers ->
    action (sqliteMarketArchive db shards writers fixedClock)

buildLegacyLayout :: FilePath -> FilePath -> IO ()
buildLegacyLayout legacyPath shardFile =
  bracket (open legacyPath) close $ \conn -> do
    execute conn "ATTACH DATABASE ? AS shard" (Only shardFile)
    traverse_
      ( \table ->
          execute_
            conn
            (Query ("CREATE TABLE main." <> table <> " AS SELECT * FROM shard." <> table))
      )
      (sharedMarketTables <> perMarketTables)
    execute_ conn "DELETE FROM market_layout"
    execute_ conn "DETACH DATABASE shard"

removeIfExists :: FilePath -> IO ()
removeIfExists path = doesFileExist path >>= (`when` removeFile path)

spec :: Spec
spec = do
  describe "Adapters.Sqlite.MarketArchive" $ do
    it "creates one market per owner and finds it again" $ do
      withArchive $ \store archive -> do
        userId <- insertUser store "alice"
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

    it "reloads identically when ticks are persisted as coalesced batches" $ do
      withArchive $ \_ archive -> do
        let st0 = initialMarket 15
        marketId <- createMarket archive Guest (toStoredMarket Running st0)
        let persistBatched targetTicks st
              | marketTicks st >= targetTicks = pure st
              | otherwise = do
                  let steps = stepMarketBatch (min 4 (targetTicks - marketTicks st)) st
                      batches = [toWriteBatch marketId next delta | (next, delta) <- steps]
                  case (coalesceWriteBatches batches, reverse steps) of
                    (Just merged, (finalState, _) : _) -> do
                      saveBatch archive merged `shouldReturn` BatchSaved
                      persistBatched targetTicks finalState
                    _ -> pure st
        st40 <- persistBatched 40 st0
        marketTicks st40 `shouldBe` 40
        loadMarket archive marketId `shouldReturn` Just (toStoredMarket Running st40)

    it "persists the session close and reopens the next session" $ do
      withArchive $ \store archive -> do
        let st0 = (initialMarket 31) {marketClock = closeSeconds - 2}
        marketId <- createMarket archive Guest (toStoredMarket Paused st0)
        st2 <- persistSteps archive marketId 2 st0
        marketSessionNo st2 `shouldBe` 2
        loadMarket archive marketId `shouldReturn` Just (toStoredMarket Paused st2)
        sessions <-
          withMarketConnection store marketId $ \conn ->
            query_
              conn
              "SELECT session_no, closed_at IS NOT NULL FROM market_sessions ORDER BY session_no"
              :: IO [(Int, Bool)]
        sessions `shouldBe` [(1, True), (2, False)]
        dailyCount <-
          withMarketConnection store marketId $ \conn ->
            query_ conn "SELECT COUNT(*) FROM candles_daily WHERE day_index = 121" :: IO [Only Int]
        dailyCount `shouldBe` [Only 22]

    it "keeps markets isolated from each other" $ do
      withArchive $ \store archive -> do
        userId <- insertUser store "bob"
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
      withArchive $ \store archive -> do
        userId <- insertUser store "carol"
        marketId <-
          createMarket archive (OwnedBy userId) (toStoredMarket Running (initialMarket 3))
        _ <- persistSteps archive marketId 20 (initialMarket 3)
        removeUser (directoryOf store) userId `shouldReturn` True
        findMarket archive (OwnedBy userId) `shouldReturn` Nothing
        loadMarket archive marketId `shouldReturn` Nothing
        remaining <-
          withMarketConnection store marketId $ \conn ->
            query_
              conn
              "SELECT (SELECT COUNT(*) FROM quotes) + (SELECT COUNT(*) FROM trades) \
              \+ (SELECT COUNT(*) FROM candles_minute) + (SELECT COUNT(*) FROM sector_means)"
              :: IO [Only Int]
        remaining `shouldBe` [Only 0]

    it "spreads markets over the shards and keeps each market in one shard" $ do
      withArchive $ \store archive -> do
        first <- createMarket archive Guest (toStoredMarket Running (initialMarket 1))
        userId <- insertUser store "dave"
        second <-
          createMarket archive (OwnedBy userId) (toStoredMarket Running (initialMarket 2))
        let storedIn marketId =
              withMarketConnection store marketId $ \conn ->
                map fromOnly <$> (query_ conn "SELECT market_id FROM market_state" :: IO [Only Int])
        storedIn first `shouldReturn` [marketKeyOf first]
        storedIn second `shouldReturn` [marketKeyOf second]

  describe "GroupCommitWriter" $ do
    it "commits concurrent writes and fails only the broken one" $ do
      withDatabase $ \db ->
        withGroupCommitWriter db 8 $ \writer -> do
          withWriteConnection db $ \conn ->
            execute_ conn "CREATE TABLE gc_probe (id INTEGER PRIMARY KEY)"
          let insertProbe n session =
                execute (sessionConnection session) "INSERT INTO gc_probe (id) VALUES (?)" (Only n)
              brokenWrite session =
                execute_ (sessionConnection session) "INSERT INTO missing_table VALUES (1)"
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
          submitWrite
            writer
            (\session -> query_ (sessionConnection session) "SELECT 41 + 1" :: IO [Only Int])
            `shouldReturn` [Only 42]

    it "reports a batch for a deleted market as missing and writes nothing" $ do
      withArchive $ \store archive -> do
        userId <- insertUser store "erin"
        let st0 = initialMarket 4
        marketId <- createMarket archive (OwnedBy userId) (toStoredMarket Running st0)
        removeUser (directoryOf store) userId `shouldReturn` True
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
        snapshotStocks snap `shouldBe` map stockSnapshotOf (listOrderedStocks st)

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

  describe "Infrastructure.Database.MarketShards" $ do
    it "keeps the shard count chosen when the database was created" $
      withTempDirectory "layout" $ \dir -> do
        let path = dir </> "layout.db"
        withFileStore path 3 (\_ shards -> shardCount shards `shouldBe` 3)
        withFileStore path 5 (\_ shards -> shardCount shards `shouldBe` 3)

    it "removes shard data whose market is no longer registered" $
      withTempDirectory "sweep" $ \dir -> do
        let path = dir </> "sweep.db"
        marketId <- withFileStore path 2 $ \db shards ->
          withFileArchive db shards $ \archive ->
            createMarket archive Guest (toStoredMarket Running (initialMarket 6))
        withFileStore path 2 $ \db _ ->
          withWriteConnection db (`execute_` "DELETE FROM markets")
        withFileStore path 2 $ \_ shards ->
          withShardWriteConnection
            shards
            (marketKeyOf marketId)
            (`query_` "SELECT COUNT(*) FROM market_state")
            `shouldReturn` [Only (0 :: Int)]

    it "moves the markets of a single-file database into the shards" $
      withTempDirectory "legacy" $ \dir -> do
        let sourcePath = dir </> "source.db"
            legacyPath = dir </> "legacy.db"
        (marketId, expected) <- withFileStore sourcePath 1 $ \db shards ->
          withFileArchive db shards $ \archive -> do
            marketId <- createMarket archive Guest (toStoredMarket Running (initialMarket 8))
            _ <- persistSteps archive marketId 30 (initialMarket 8)
            stored <- loadMarket archive marketId
            pure (marketId, stored)
        copyFile sourcePath legacyPath
        buildLegacyLayout legacyPath (dir </> "source.market-0.db")
        withFileStore legacyPath 2 $ \db shards -> do
          withReadConnection db legacyMarketTablesExist `shouldReturn` False
          withFileArchive db shards $ \archive ->
            loadMarket archive marketId `shouldReturn` expected

    it "loads stored markets and stock history accurately with a parallel reader pool" $
      withTempDirectory "parallel-read" $ \dir -> do
        let path = dir </> "parallel.db"
        bracket (initializeDatabase (DatabaseSettings path 4)) closeDatabase $ \db ->
          bracket (openMarketShards db (ShardSettings path 2 4)) closeMarketShards $ \shards ->
            withFileArchive db shards $ \archive -> do
              let st0 = initialMarket 19
              marketId <- createMarket archive Guest (toStoredMarket Running st0)
              st40 <- persistSteps archive marketId 40 st0
              loadMarket archive marketId `shouldReturn` Just (toStoredMarket Running st40)
              let reader = sqliteMarketReader shards
              stock <- expectJust "stock" (Map.lookup "LUMO" (marketStocks st40))
              history <- expectJust "history" =<< readStockHistory reader marketId "LUMO"
              historyDays history `shouldBe` stockDays stock
              historyMinutes history `shouldBe` toList (stockMinutes stock)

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
