module RpcTest (tests) where

import Chat.Interaction qualified as Interaction
import Control.Monad (void)
import Data.Aeson (Value, object)
import Data.Text (Text)
import Fixture qualified
import Infrastructure.JsonConnection qualified as JsonConnection
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Rpc (Rpc)
import Infrastructure.Rpc qualified as Rpc
import Infrastructure.Scope qualified as Scope
import Kernel.Error qualified as Error
import Protocol.CodexProtocol qualified as Codex
import Support qualified
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

call :: Text -> Codex.Call
call method = Codex.Call {method, params = object []}

refuse :: Rpc.Serve
refuse requestId _ = Codex.methodNotSupported requestId

accept :: Rpc.Serve
accept requestId asked =
  Codex.resultResponse requestId (Codex.serverResponse asked Interaction.Allow)

withRpc :: (Rpc -> IO a) -> IO a
withRpc test = do
  profile <- Support.profile "rpc"
  Scope.with $ \scope -> do
    process <- Support.spawn scope profile ["rpc"]
    connection <- JsonConnection.start scope Parallel.sequential process
    rpc <- Rpc.connect connection
    void (Support.ok <$> Rpc.request rpc refuse (Codex.initialize "test"))
    notified <- Rpc.notify rpc Codex.initialized
    outcome <- Support.ok notified `seq` test rpc
    JsonConnection.closeInput connection
    finished <- JsonConnection.finish connection
    pure (Support.ok finished `seq` outcome)

request :: Rpc -> Rpc.Serve -> Codex.Call -> IO Value
request rpc serve = fmap Support.ok . Rpc.request rpc serve

tests :: [TestTree]
tests =
  [ testCase "notifications before response are kept" . withRpc $ \rpc -> do
      result <- request rpc refuse Codex.accountRead
      deferred <- Support.ok <$> Rpc.nextNotification rpc refuse
      assertEqual "result" (Fixture.parse "{'account':null}") result
      assertEqual "deferred" "noise" deferred.method
  , testCase "server requests are answered during request" . withRpc $ \rpc -> do
      result <- request rpc accept (call "ask")
      decision <- Support.ok <$> Rpc.nextNotification rpc refuse
      assertEqual "result" (Fixture.parse "{'ok':true}") result
      assertEqual "method" "decision" decision.method
      assertEqual "decision" (Fixture.parse "{'decision':'accept'}") decision.params
  , testCase "error responses are reported" . withRpc $ \rpc -> do
      failed <- Rpc.request rpc refuse (call "unknown")
      Support.checkError
        "error"
        (Error.ProtocolViolation "native RPC error -32000: boom")
        failed
  ]
