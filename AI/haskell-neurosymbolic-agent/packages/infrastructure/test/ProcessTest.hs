module ProcessTest (tests) where

import Data.Aeson (Value (Null, String))
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Clock (diffUTCTime, getCurrentTime)
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Operation qualified as Operation
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Process qualified as Process
import Infrastructure.Profile qualified as Profile
import Infrastructure.Scope qualified as Scope
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.JsonAccess qualified as Json
import Protocol.JsonLine qualified as JsonLine
import Support qualified
import System.Directory (canonicalizePath, getCurrentDirectory)
import System.Environment (setEnv)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

receiveFrom :: [Text] -> Int -> IO (Either Error Value)
receiveFrom arguments maxLineBytes = do
  profile <- Support.profile "receive"
  Scope.with $ \scope -> do
    process <- Support.spawn scope profile arguments
    connection <- JsonConnection.startWith scope maxLineBytes Parallel.sequential process
    JsonConnection.receive connection

tests :: [TestTree]
tests =
  [ testCase "environment is scrubbed and profile scoped" $ do
      setEnv "ANTHROPIC_API_KEY" "secret"
      profile <- Support.profile "environment"
      output <- Scope.with $ \scope -> do
        process <- Support.spawn scope profile ["echo-environment"]
        connection <- JsonConnection.start scope Parallel.sequential process
        received <- Support.ok <$> JsonConnection.receive connection
        finished <- JsonConnection.finish connection
        pure (Support.ok finished `seq` received)
      cwd <- getCurrentDirectory >>= canonicalizePath
      assertEqual
        "config"
        (String (Text.pack (Profile.home profile)))
        (Json.member "config" output)
      assertEqual "api key" Null (Json.member "api_key" output)
      assertEqual "cwd" (String (Text.pack cwd)) (Json.member "cwd" output)
  , testCase "missing executable is reported" $ do
      profile <- Support.profile "missing"
      described <- Process.spec profile "./missing-runtime.exe" "." []
      Support.checkError "missing" (Error.RuntimeNotFound "./missing-runtime.exe") described
  , testCase "invalid JSON is a violation" $ do
      received <- receiveFrom ["invalid-json"] JsonLine.maxBytes
      Support.checkError
        "invalid"
        (Error.ProtocolViolation "native runtime returned invalid JSON")
        received
  , testCase "oversized line is a violation" $ do
      received <- receiveFrom ["long-line"] 100
      Support.checkError
        "oversized"
        (Error.ProtocolViolation "native runtime line exceeds 100 bytes")
        received
  , testCase "closed stdout is a violation" $ do
      received <- receiveFrom ["exit", "0"] JsonLine.maxBytes
      Support.checkError
        "closed"
        (Error.ProtocolViolation "native runtime closed stdout")
        received
  , testCase "exit status is reported" $ do
      profile <- Support.profile "exit"
      result <- Scope.with $ \scope ->
        Support.spawn scope profile ["exit", "3"] >>= Process.awaitSuccess
      Support.checkError "exit" (Error.ProcessFailed 3) result
  , testCase "timeout terminates runtime" $ do
      profile <- Support.profile "timeout"
      pid <- newIORef 0
      started <- getCurrentTime
      result <- Operation.run 0.3 $ \scope -> do
        process <- Support.spawn scope profile ["hang"]
        writeIORef pid (Process.pid process)
        connection <- JsonConnection.start scope Parallel.sequential process
        ready <- JsonConnection.receive connection
        either (pure . Left) (const (JsonConnection.receive connection)) ready
      finished <- getCurrentTime
      terminated <- readIORef pid >>= Support.eventuallyDead
      Support.checkError "timeout" Error.TimedOut result
      assertBool "prompt" (diffUTCTime finished started < 5)
      assertBool "terminated" terminated
  , testCase "cancellation terminates grandchildren" $ do
      profile <- Support.profile "grandchild"
      grandchild <- newIORef 0
      result <- Operation.run 0.5 $ \scope -> do
        process <- Support.spawn scope profile ["spawn-grandchild"]
        connection <- JsonConnection.start scope Parallel.sequential process
        announced <- JsonConnection.receive connection
        case announced of
          Left failure -> pure (Left failure)
          Right message -> do
            writeIORef grandchild (fromMaybe 0 (Json.int (Json.member "grandchild" message)))
            JsonConnection.receive connection
      child <- readIORef grandchild
      terminated <- Support.eventuallyDead child
      Support.checkError "timeout" Error.TimedOut result
      assertBool "grandchild was started" (child > 0)
      assertBool "grandchild terminated" terminated
  ]
