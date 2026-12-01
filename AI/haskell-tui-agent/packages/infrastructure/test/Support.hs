module Support
  ( ok
  , checkError
  , errorMessage
  , fakeRuntime
  , freshRoot
  , profile
  , spawn
  , eventuallyDead
  , context
  , contextWith
  , withScenario
  , recorded
  , signIn
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, bracket_, try)
import Data.Aeson (Value)
import Data.Aeson qualified as Aeson
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Stack (HasCallStack)
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Process (Process)
import Infrastructure.Process qualified as Process
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.RuntimeContext (RuntimeContext (RuntimeContext))
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import System.Directory
  ( findExecutable
  , getCurrentDirectory
  , getTemporaryDirectory
  , removePathForcibly
  )
import System.Environment (setEnv)
import System.FilePath ((</>))
import System.Posix.Signals (nullSignal, signalProcess)
import Test.Tasty.HUnit (Assertion, assertEqual)

ok :: (HasCallStack) => Either Error a -> a
ok = either (error . Text.unpack . Error.toMessage) id

errorMessage :: Either Error a -> Text
errorMessage = either Error.toMessage (const "ok")

checkError :: String -> Error -> Either Error a -> Assertion
checkError label expected result =
  assertEqual label (Error.toMessage expected) (errorMessage result)

fakeRuntime :: IO FilePath
fakeRuntime = findExecutable "fake-runtime" >>= maybe (fail "fake-runtime is not on PATH") pure

freshRoot :: String -> IO FilePath
freshRoot name = do
  temporary <- getTemporaryDirectory
  let root = temporary </> "haskell-agent-test" </> name
  removePathForcibly root
  pure root

profile :: String -> IO Profile
profile name = do
  root <- freshRoot name
  ok <$> Profile.prepare root Provider.Claude

spawn :: Scope -> Profile -> [Text] -> IO Process
spawn scope target arguments = do
  executable <- fakeRuntime
  cwd <- getCurrentDirectory
  description <- ok <$> Process.spec target executable cwd arguments
  ok <$> Process.spawn scope description

isAlive :: Int -> IO Bool
isAlive pid = do
  probed <- try (signalProcess nullSignal (fromIntegral pid))
  pure (either (\(_ :: IOException) -> False) (const True) probed)

eventuallyDead :: Int -> IO Bool
eventuallyDead pid = wait (200 :: Int)
  where
    wait remaining = do
      alive <- isAlive pid
      if not alive
        then pure True
        else
          if remaining == 0
            then pure False
            else threadDelay 10000 >> wait (remaining - 1)

contextWith :: Parallel -> Provider -> String -> IO RuntimeContext
contextWith parallel provider name = do
  root <- freshRoot name
  prepared <- ok <$> Profile.prepare root provider
  executable <- fakeRuntime
  cwd <- getCurrentDirectory
  pure
    RuntimeContext
      { profile = prepared
      , executable
      , cwd
      , timeout = 10
      , clientVersion = "test"
      , parallel
      }

context :: Provider -> String -> IO RuntimeContext
context = contextWith Parallel.sequential

withScenario :: String -> IO a -> IO a
withScenario scenario =
  bracket_ (setEnv "FAKE_SCENARIO" scenario) (setEnv "FAKE_SCENARIO" "normal")

recorded :: RuntimeContext -> FilePath -> IO Value
recorded target name =
  Aeson.eitherDecodeFileStrict (Profile.home target.profile </> name) >>= either fail pure

signIn :: RuntimeContext -> IO ()
signIn target = writeFile (Profile.home target.profile </> "logged-in") ""
