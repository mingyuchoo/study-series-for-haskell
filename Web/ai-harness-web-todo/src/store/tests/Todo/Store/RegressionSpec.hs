{-# LANGUAGE OverloadedStrings #-}

module Todo.Store.RegressionSpec (
  spec,
) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (SomeException, throwIO, try)
import Data.Either (isRight)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime (..), fromGregorian, secondsToDiffTime)
import Database.SQLite.Simple (Connection, Error (..), Only (..), SQLError (..), query_)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Hspec (Spec, describe, it, shouldBe)
import Todo.Core.Repository (NewTodo (..), TodoRepository (..))
import Todo.Core.Types (ListId (..), Priority (..), Title (..))
import Todo.Store.Migration (withBusyRetry)
import Todo.Store.Sqlite (openStore, runSqlite, withStore)

fixedNow :: UTCTime
fixedNow = UTCTime (fromGregorian 2026 8 22) (secondsToDiffTime 0)

newTodoNamed :: Text -> NewTodo
newTodoNamed title =
  NewTodo
    { newTitle = Title title
    , newListId = ListId "inbox"
    , newPriority = Normal
    , newTags = Set.empty
    , newDueOn = Nothing
    , newCreatedAt = fixedNow
    }

writesPerWriter :: Int
writesPerWriter = 25

readsPerReader :: Int
readsPerReader = 25

writeSeries :: Connection -> Text -> IO ()
writeSeries conn prefix =
  mapM_
    (\i -> runSqlite conn (insertTodo (newTodoNamed (prefix <> T.pack (show i)))))
    [1 .. writesPerWriter]

openAndInsert :: FilePath -> Text -> IO ()
openAndInsert path prefix = do
  conn <- openStore path
  _ <- runSqlite conn (insertTodo (newTodoNamed prefix))
  pure ()

readSeries :: Connection -> IO ()
readSeries conn = mapM_ (\_ -> runSqlite conn allTodos) [1 .. readsPerReader]

concurrently_ :: [IO ()] -> IO [Bool]
concurrently_ actions = do
  slots <- mapM (const newEmptyMVar) actions
  mapM_
    (\(action, slot) -> forkIO (try action >>= \outcome -> putMVar slot (outcome :: Either SomeException ())))
    (zip actions slots)
  map isRight <$> mapM takeMVar slots

spec :: Spec
spec = describe "INC-2026-001 회귀" $ do
  it "연결은 WAL 저널 모드를 사용한다" $ do
    modes <- withSystemTempDirectory "store-wal" $ \dir ->
      withStore (dir </> "todo.db") $ \conn ->
        query_ conn "PRAGMA journal_mode"
    map fromOnly modes `shouldBe` ["wal" :: Text]

  it "두 표면이 같은 파일을 동시에 처음 열어도 실패하지 않는다" $
    withSystemTempDirectory "store-open-race" $ \dir -> do
      let path = dir </> "todo.db"
      outcomes <-
        concurrently_
          [ openAndInsert path "web"
          , openAndInsert path "api"
          , openAndInsert path "cli"
          ]

      outcomes `shouldBe` [True, True, True]

      conn <- openStore path
      stored <- runSqlite conn allTodos
      length stored `shouldBe` 3

  it "세 표면이 같은 파일에 동시에 써도 잠금 오류로 실패하지 않는다" $
    withSystemTempDirectory "store-concurrent" $ \dir -> do
      let path = dir </> "todo.db"
      cli <- openStore path
      api <- openStore path
      web <- openStore path

      outcomes <-
        concurrently_
          [ writeSeries cli "cli-"
          , writeSeries api "api-"
          , writeSeries web "web-"
          ]

      outcomes `shouldBe` [True, True, True]

      stored <- runSqlite cli allTodos
      length stored `shouldBe` writesPerWriter * 3

  it "브라우저 탭이 계속 읽는 동안에도 다른 표면이 쓸 수 있다" $
    withSystemTempDirectory "store-reader" $ \dir -> do
      let path = dir </> "todo.db"
      web <- openStore path
      cli <- openStore path
      api <- openStore path

      outcomes <-
        concurrently_
          [ readSeries web
          , writeSeries cli "cli-"
          , writeSeries api "api-"
          ]

      outcomes `shouldBe` [True, True, True]

      seen <- runSqlite web allTodos
      length seen `shouldBe` writesPerWriter * 2

  describe "기동 경합 재시도" $ do
    it "SQLITE_BUSY로 실패한 동작을 다시 시도한다" $ do
      remaining <- newIORef (3 :: Int)
      value <- withBusyRetry $ do
        left <- atomicModifyIORef' remaining (\n -> (max 0 (n - 1), n))
        case left > 0 of
          True -> throwIO (busyError "database is locked")
          False -> pure "성공"
      value `shouldBe` ("성공" :: String)
      readIORef remaining >>= (`shouldBe` 0)

    it "SQLITE_LOCKED도 재시도 대상이다" $ do
      tried <- newIORef (2 :: Int)
      value <- withBusyRetry $ do
        left <- atomicModifyIORef' tried (\n -> (max 0 (n - 1), n))
        case left > 0 of
          True -> throwIO ((busyError "table is locked"){sqlError = ErrorLocked})
          False -> pure ("성공" :: String)
      value `shouldBe` "성공"

    it "다른 오류는 재시도하지 않고 그대로 올린다" $ do
      calls <- newIORef (0 :: Int)
      outcome <-
        try
          ( withBusyRetry $ do
              _ <- atomicModifyIORef' calls (\n -> (n + 1, n))
              throwIO ((busyError "no such table"){sqlError = ErrorError})
          )
          :: IO (Either SQLError ())
      isRight outcome `shouldBe` False
      readIORef calls >>= (`shouldBe` 1)

    it "재시도가 무한하지 않고 원래 오류를 올린다" $ do
      calls <- newIORef (0 :: Int)
      outcome <-
        try
          ( withBusyRetry $ do
              _ <- atomicModifyIORef' calls (\n -> (n + 1, n))
              throwIO (busyError "database is locked")
                :: IO ()
          )
          :: IO (Either SQLError ())
      isRight outcome `shouldBe` False
      attempts <- readIORef calls
      attempts `shouldBe` 11

busyError :: Text -> SQLError
busyError detail =
  SQLError
    { sqlError = ErrorBusy
    , sqlErrorDetails = detail
    , sqlErrorContext = "테스트"
    }
