module Main (main) where

import Application.Contexts.ManageAccount qualified as ManageAccount
import Application.Contexts.SignIn qualified as SignIn
import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Operation (Operation)
import Application.Operation qualified as Operation
import Application.Roles.AccountKeeper (AccountKeeper)
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion (..))
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Control.Concurrent (MVar, newEmptyMVar, putMVar, takeMVar, threadDelay, tryPutMVar)
import Control.Concurrent.Async (mapConcurrently_, race, race_)
import Control.Concurrent.STM
  ( TQueue
  , atomically
  , flushTQueue
  , newTQueueIO
  , readTQueue
  , writeTQueue
  )
import Control.Exception
  ( SomeAsyncException
  , SomeException
  , catch
  , fromException
  , throwIO
  )
import Control.Monad (unless, void, when)
import Data.Char (toUpper)
import Data.Either (fromLeft)
import Data.Foldable (for_)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Identity.AuthStatus (AuthStatus)
import Infrastructure.AntigravityAccount qualified as AntigravityAccount
import Infrastructure.AntigravityChat qualified as AntigravityChat
import Infrastructure.ClaudeAccount qualified as ClaudeAccount
import Infrastructure.ClaudeChat qualified as ClaudeChat
import Infrastructure.Clipboard qualified as Clipboard
import Infrastructure.CodexAccount qualified as CodexAccount
import Infrastructure.CodexChat qualified as CodexChat
import Infrastructure.History qualified as History
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Platform qualified as Platform
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.RuntimeContext (RuntimeContext (RuntimeContext))
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Infrastructure.SystemBrowser qualified as SystemBrowser
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Presentation.App qualified as App
import Presentation.AppInfo qualified as AppInfo
import Presentation.Layout qualified as Layout
import Presentation.View qualified as View
import System.Directory (getCurrentDirectory)
import System.Environment (getArgs, lookupEnv)
import System.Exit (ExitCode (ExitFailure), exitWith)
import System.IO (hIsTerminalDevice, stderr, stdin, stdout)
import Terminal (Terminal)
import Terminal qualified
import Text.Read (readMaybe)

data Session = Session
  { scope :: Scope
  , parallel :: Parallel
  , post :: App.Message -> IO ()
  , operation :: IORef (Operation (MVar ()) (MVar Interaction.Response))
  , history :: Bool
  }

defaultTimeout :: Double
defaultTimeout = 300

armDelayMicroseconds :: Int
armDelayMicroseconds = 500000

nonEmpty :: Maybe String -> Maybe String
nonEmpty = \case
  Just value | not (null value) -> Just value
  _ -> Nothing

executableOverride :: Provider -> IO (Maybe String)
executableOverride provider =
  nonEmpty
    <$> lookupEnv
      ("HASKELL_AGENT_" <> map toUpper (Text.unpack (Provider.name provider)) <> "_EXECUTABLE")

defaultExecutable :: Provider -> String
defaultExecutable = \case
  Provider.Antigravity -> "agy"
  provider -> Text.unpack (Provider.name provider)

workerCount :: IO Int
workerCount = do
  configured <- lookupEnv "HASKELL_AGENT_DOMAINS"
  case configured >>= readMaybe of
    Just count | count >= 0 -> pure count
    _ -> Parallel.defaultWorkerCount

runtimeContext :: Session -> Provider -> IO (Either Error RuntimeContext)
runtimeContext session provider = do
  root <- Profile.defaultRoot
  prepared <- Profile.prepare root provider
  executable <- fromMaybe (defaultExecutable provider) <$> executableOverride provider
  cwd <- getCurrentDirectory
  pure $ do
    profile <- prepared
    Right
      RuntimeContext
        { profile
        , executable
        , cwd
        , timeout = defaultTimeout
        , clientVersion = AppInfo.version
        , parallel = session.parallel
        }

account :: RuntimeContext -> AccountKeeper IO
account context = case RuntimeContext.provider context of
  Provider.Claude -> ClaudeAccount.make context
  Provider.Codex -> CodexAccount.make context
  Provider.Antigravity -> AntigravityAccount.make context

chat :: RuntimeContext -> Agent IO
chat context = case RuntimeContext.provider context of
  Provider.Claude -> ClaudeChat.make context
  Provider.Codex -> CodexChat.make context
  Provider.Antigravity -> AntigravityChat.make context

transition
  :: Session
  -> Operation.Input (MVar ()) (MVar Interaction.Response)
  -> IO (Operation.Release (MVar ()) (MVar Interaction.Response))
transition session event =
  atomicModifyIORef' session.operation (`Operation.step` event)

record :: Session -> Operation.Input (MVar ()) (MVar Interaction.Response) -> IO ()
record session = void . transition session

answer :: Session -> Interaction.Response -> IO ()
answer session response = do
  release <- transition session Operation.Answered
  case release of
    Operation.Answer waiting -> putMVar waiting response
    _ -> pure ()

cancel :: Session -> IO ()
cancel session = do
  release <- transition session Operation.Cancelled
  case release of
    Operation.Cancel cancelled -> void (tryPutMVar cancelled ())
    _ -> pure ()

withContext
  :: Session -> Provider -> (RuntimeContext -> IO (Either Error a)) -> IO (Either Error a)
withContext session provider use = runtimeContext session provider >>= either (pure . Left) use

unexpected :: SomeException -> IO (Either Error a)
unexpected failure = case fromException failure of
  Just (interruption :: SomeAsyncException) -> throwIO interruption
  Nothing ->
    pure (Left (Error.InvalidInput ("Unexpected failure: " <> Text.pack (show failure))))

guarded :: IO (Either Error a) -> IO (Either Error a)
guarded action = action `catch` unexpected

runOperation :: Session -> IO (Either Error a) -> (Either Error a -> IO ()) -> IO ()
runOperation session action report = do
  cancelled <- newEmptyMVar
  record session (Operation.Started cancelled)
  Scope.fork session.scope $ do
    result <- fromLeft (Left Error.Cancelled) <$> race (guarded action) (takeMVar cancelled)
    record session Operation.Finished
    report result
    session.post App.Finished

ask :: Session -> Interaction.Request -> IO Interaction.Response
ask session request = do
  answered <- newEmptyMVar
  record session (Operation.Asked answered)
  session.post (App.Asked request)
  takeMVar answered

operator :: Session -> Operator IO
operator session = Operator {emit = session.post . App.AgentEvent, respond = ask session}

checkAll :: Session -> [Provider] -> IO (Either Error ())
checkAll session providers = do
  mapConcurrently_ check providers
  pure (Right ())
  where
    check provider = do
      status <- guarded (withContext session provider (ManageAccount.status . account))
      session.post (App.StatusChecked provider status)

signIn :: Session -> Provider -> Bool -> IO (Either Error AuthStatus)
signIn session provider deviceCode =
  withContext session provider $ \context ->
    SignIn.run
      (account context)
      SystemBrowser.make
      deviceCode
      True
      (session.post . App.AgentEvent)

withProfile :: Provider -> (Profile -> IO (Either Error a)) -> IO (Either Error a)
withProfile provider use = guarded $ do
  root <- Profile.defaultRoot
  Profile.prepare root provider >>= either (pure . Left) use

loadHistory :: Session -> Provider -> IO ()
loadHistory session provider =
  when session.history $
    withProfile provider History.recent
      >>= session.post . either App.HistoryFailed (App.HistoryLoaded provider)

recordHistory :: Session -> Provider -> Maybe Text -> Text -> IO ()
recordHistory session provider sessionId text =
  when session.history $ do
    cwd <- getCurrentDirectory
    withProfile provider (\profile -> History.append profile cwd sessionId text)
      >>= either (session.post . App.HistoryFailed) pure

recordSession :: Session -> Provider -> Text -> Text -> IO ()
recordSession session provider sessionId text =
  when (session.history && not (Text.null sessionId)) $ do
    cwd <- getCurrentDirectory
    withProfile provider (\profile -> History.recordSession profile cwd sessionId text)
      >>= either (session.post . App.HistoryFailed) pure

toSessionEntry :: History.SessionInfo -> App.SessionEntry
toSessionEntry info =
  App.SessionEntry
    { id = info.id
    , time = info.time
    , cwd = info.cwd
    , preview = info.preview
    }

loadSessions :: Session -> Provider -> IO ()
loadSessions session provider =
  withProfile provider History.recentSessions
    >>= session.post . App.SessionsLoaded provider . fmap (map toSessionEntry)

historyEnabled :: IO Bool
historyEnabled = (/= Just "off") <$> lookupEnv "HASKELL_AGENT_HISTORY"

perform :: Session -> App.Action -> IO Bool
perform session = \case
  App.LoadHistory provider -> loadHistory session provider >> pure True
  App.ListSessions provider -> loadSessions session provider >> pure True
  App.CheckStatus providers -> do
    runOperation session (checkAll session providers) $ \case
      Right () -> pure ()
      Left failure -> for_ providers (\provider -> session.post (App.StatusChecked provider (Left failure)))
    pure True
  App.SignIn provider deviceCode -> do
    runOperation
      session
      (signIn session provider deviceCode)
      (session.post . App.SignInFinished provider)
    pure True
  App.SignOut provider -> do
    runOperation
      session
      (withContext session provider (ManageAccount.logout . account))
      (session.post . App.SignOutFinished provider)
    pure True
  App.ListModels provider -> do
    runOperation
      session
      (withContext session provider (ManageAccount.models . account))
      (session.post . App.ModelsListed provider)
    pure True
  App.SendTurn conversation text -> do
    recordHistory
      session
      (Conversation.provider conversation)
      (Conversation.sessionId conversation)
      text
    runOperation
      session
      ( withContext session (Conversation.provider conversation) $ \context ->
          TakeTurn.run (chat context) (operator session) conversation text
      )
      $ \result -> do
        case result of
          Right (_, Completion {sessionId}) ->
            recordSession session (Conversation.provider conversation) sessionId text
          Left _ -> pure ()
        session.post (App.TurnFinished result)
    pure True
  App.Respond response -> answer session response >> pure True
  App.Cancel -> cancel session >> pure True
  App.Arm serial -> do
    Scope.fork
      session.scope
      (threadDelay armDelayMicroseconds >> session.post (App.Armed serial))
    pure True
  App.CopyClipboard text -> do
    Scope.fork
      session.scope
      (Clipboard.copy text >>= either (session.post . App.ClipboardFailed) pure)
    pure True
  App.Quit -> pure False

performAll :: Session -> [App.Action] -> IO Bool
performAll session actions = and <$> traverse (perform session) actions

runUi :: Session -> Terminal -> TQueue App.Message -> IO ()
runUi session terminal messages = do
  size <- Terminal.size terminal
  let (model, actions) =
        App.start Provider.Claude (Layout.Map (Parallel.map session.parallel)) size
  continue <- performAll session actions
  when continue (loop model)
  where
    loop model = do
      uncurry (Terminal.draw terminal) (View.render model)
      pending <- atomically ((:) <$> readTQueue messages <*> flushTQueue messages)
      (next, continue) <- step model pending
      when continue (loop next)
    step model = \case
      [] -> pure (model, True)
      message : rest -> do
        let (next, actions) = App.update model message
        continue <- performAll session actions
        let following
              | continue = step next rest
              | otherwise = pure (next, False)
        following

runApplication :: IO ()
runApplication = do
  messages <- newTQueueIO
  workers <- workerCount
  operation <- newIORef Operation.idle
  history <- historyEnabled
  let post = atomically . writeTQueue messages
  Terminal.with $ \terminal ->
    Scope.with $ \scope -> do
      let session =
            Session
              { scope
              , parallel = Parallel.create Parallel.offloadThreshold workers
              , post
              , operation
              , history
              }
      Scope.fork scope (Terminal.readEvents terminal post)
      race_ (runUi session terminal messages) Platform.awaitTermination

usage :: Text
usage =
  AppInfo.name
    <> " "
    <> AppInfo.version
    <> " takes no arguments; run it in a terminal to open the interactive interface."

main :: IO ()
main = do
  arguments <- getArgs
  unless (null arguments) $ do
    Text.hPutStrLn stderr usage
    exitWith (ExitFailure 2)
  interactive <- (&&) <$> hIsTerminalDevice stdin <*> hIsTerminalDevice stdout
  unless interactive $ do
    Text.hPutStrLn stderr (AppInfo.name <> " needs an interactive terminal.")
    exitWith (ExitFailure 1)
  Platform.ignoreBrokenPipe
  runApplication
