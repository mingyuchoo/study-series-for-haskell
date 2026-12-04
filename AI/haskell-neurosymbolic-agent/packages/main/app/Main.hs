module Main (main) where

import Application.Contexts.CheckProject qualified as CheckProject
import Application.Contexts.ManageAccount qualified as ManageAccount
import Application.Contexts.SignIn qualified as SignIn
import Application.Contexts.TakeCheckedTurn qualified as TakeCheckedTurn
import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Contexts.TestProperty qualified as TestProperty
import Application.Contexts.VerifyClaim qualified as VerifyClaim
import Application.Operation (Operation)
import Application.Operation qualified as Operation
import Application.Roles.AccountKeeper (AccountKeeper)
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier (Verifier))
import Application.Roles.Verifier qualified as Verifier
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Control.Concurrent
  ( MVar
  , modifyMVar
  , newEmptyMVar
  , newMVar
  , putMVar
  , takeMVar
  , threadDelay
  , tryPutMVar
  )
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
import Data.Bifunctor (bimap)
import Data.Char (toUpper)
import Data.Either (fromLeft)
import Data.Foldable (for_, traverse_)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Identity.AuthStatus (AuthStatus)
import Infrastructure.AntigravityAccount qualified as AntigravityAccount
import Infrastructure.AntigravityChat qualified as AntigravityChat
import Infrastructure.ClaudeAccount qualified as ClaudeAccount
import Infrastructure.ClaudeChat qualified as ClaudeChat
import Infrastructure.CodexAccount qualified as CodexAccount
import Infrastructure.CodexChat qualified as CodexChat
import Infrastructure.History qualified as History
import Infrastructure.LeanCheck (LeanCheck)
import Infrastructure.LeanCheck qualified as LeanCheck
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.ProjectCheck qualified as ProjectCheck
import Infrastructure.PropertyTest qualified as PropertyTest
import Infrastructure.RuntimeContext (RuntimeContext (RuntimeContext))
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Infrastructure.SystemBrowser qualified as SystemBrowser
import Infrastructure.WorkDirectory qualified as WorkDirectory
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Presentation.App qualified as App
import Presentation.AppInfo qualified as AppInfo
import Presentation.Command qualified as Command
import Presentation.Layout qualified as Layout
import Presentation.View qualified as View
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Library qualified as Library
import Reasoning.ProjectCheck qualified as Check
import Reasoning.Verification (Outcome)
import System.Directory (getCurrentDirectory)
import System.Environment (getArgs, lookupEnv)
import System.Exit (ExitCode (ExitFailure), exitWith)
import System.IO (stderr)
import System.Posix.IO (stdInput, stdOutput)
import System.Posix.Signals
  ( Handler (Catch, Ignore)
  , installHandler
  , sigHUP
  , sigPIPE
  , sigTERM
  )
import System.Posix.Terminal (queryTerminal)
import Terminal (Terminal)
import Terminal qualified
import Text.Read (readMaybe)

data Session = Session
  { scope :: Scope
  , parallel :: Parallel
  , post :: App.Message -> IO ()
  , operation :: IORef (Operation (MVar ()) (MVar Interaction.Response))
  , history :: Bool
  , lean :: MVar (Maybe LeanCheck)
  , directory :: IORef FilePath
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
  cwd <- readIORef session.directory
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
    cwd <- readIORef session.directory
    withProfile provider (\profile -> History.append profile cwd sessionId text)
      >>= either (session.post . App.HistoryFailed) pure

leanExecutable :: IO String
leanExecutable = fromMaybe "lean" . nonEmpty <$> lookupEnv "HASKELL_AGENT_LEAN_EXECUTABLE"

announceIsolation :: Session -> LeanCheck.Isolation -> IO ()
announceIsolation session = \case
  LeanCheck.Confined -> pure ()
  LeanCheck.Unconfined reason ->
    session.post
      (App.AgentEvent (Event.Status ("Lean runs without a sandbox: " <> reason <> ".")))

leanProject :: IO (Either Error (LeanCheck.Settings -> LeanCheck.Settings))
leanProject = do
  project <- nonEmpty <$> lookupEnv "HASKELL_AGENT_LEAN_PROJECT"
  imports <- nonEmpty <$> lookupEnv "HASKELL_AGENT_LEAN_IMPORTS"
  pure $ case project of
    Nothing -> Right id
    Just directory ->
      bimap
        (Error.VerifierFailed . ("HASKELL_AGENT_LEAN_IMPORTS: " <>))
        (LeanCheck.withProject directory)
        (Library.parse (Text.pack (fromMaybe "Mathlib" imports)))

leanSettings :: IO (Either Error LeanCheck.Settings)
leanSettings = do
  root <- Profile.defaultRoot
  executable <- leanExecutable
  fmap
    (\adjust -> adjust (LeanCheck.defaultSettings root) {LeanCheck.executable = executable})
    <$> leanProject

announceLoading :: Session -> LeanCheck.Settings -> IO ()
announceLoading session settings =
  unless (null settings.imports) $
    session.post
      ( App.AgentEvent
          ( Event.Status
              ( "Loading "
                  <> Text.intercalate ", " (map Library.toText settings.imports)
                  <> " (the first check can take a while)."
              )
          )
      )

leanCheck :: Session -> IO (Either Error LeanCheck)
leanCheck session = modifyMVar session.lean $ \case
  Just ready -> pure (Just ready, Right ready)
  Nothing -> do
    chosen <- leanSettings
    traverse_ (announceLoading session) chosen
    prepared <- either (pure . Left) LeanCheck.prepare chosen
    traverse_ (announceIsolation session . LeanCheck.isolation) prepared
    pure (either (const Nothing) Just prepared, prepared)

lazyVerifier :: Session -> IO (Verifier IO)
lazyVerifier session = do
  chosen <- leanSettings
  pure
    Verifier
      { name = "Lean"
      , libraries = either (const []) (.imports) chosen
      , check = \inquiry ->
          leanCheck session
            >>= either (pure . Left) (\lean -> (LeanCheck.verifier lean).check inquiry)
      }

verifyClaim
  :: Session -> Conversation -> Claim -> IO (Either Error (Conversation, Outcome))
verifyClaim session conversation claim =
  withContext session (Conversation.provider conversation) $ \context ->
    leanCheck session
      >>= traverse
        ( \lean ->
            VerifyClaim.run
              (chat context)
              (LeanCheck.verifier lean)
              (operator session)
              conversation
              claim
        )

checkTimeout :: IO Double
checkTimeout = do
  configured <- lookupEnv "HASKELL_AGENT_CHECK_TIMEOUT"
  pure $ case configured >>= readMaybe of
    Just seconds | seconds > 0 -> seconds
    _ -> ProjectCheck.defaultTimeout

historyEnabled :: IO Bool
historyEnabled = (/= Just "off") <$> lookupEnv "HASKELL_AGENT_HISTORY"

takeTurn :: Session -> Conversation -> Text -> Command.Checking -> IO ()
takeTurn session conversation composed checked =
  runOperation
    session
    ( withContext session (Conversation.provider conversation) $ \context ->
        case checked of
          Command.NoChecking -> TakeTurn.run (chat context) (operator session) conversation composed
          chosen -> do
            checker <- lazyVerifier session
            TakeCheckedTurn.run
              (chosen == Command.CheckAsked)
              (chat context)
              checker
              (operator session)
              conversation
              composed
    )
    (session.post . App.TurnFinished)

perform :: Session -> App.Action -> IO Bool
perform session = \case
  App.LoadHistory provider -> loadHistory session provider >> pure True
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
  App.SendTurn conversation text report checked -> do
    recordHistory
      session
      (Conversation.provider conversation)
      (Conversation.sessionId conversation)
      text
    takeTurn session conversation (Check.attach report text) checked
    pure True
  App.SendRepair conversation composed checked ->
    takeTurn session conversation composed checked >> pure True
  App.RunCheck command -> do
    cwd <- readIORef session.directory
    timeout <- checkTimeout
    runOperation
      session
      ( CheckProject.run
          (ProjectCheck.make ProjectCheck.Settings {cwd, timeout})
          (operator session)
          command
      )
      (session.post . App.CheckFinished . void)
    pure True
  App.TestProperty conversation runner claim -> do
    recordHistory
      session
      (Conversation.provider conversation)
      (Conversation.sessionId conversation)
      ("/property " <> Claim.toText claim)
    cwd <- readIORef session.directory
    timeout <- checkTimeout
    runOperation
      session
      ( withContext session (Conversation.provider conversation) $ \context ->
          TestProperty.run
            (chat context)
            (PropertyTest.make ProjectCheck.Settings {cwd, timeout})
            (operator session)
            conversation
            runner
            claim
      )
      (session.post . App.PropertyFinished)
    pure True
  App.VerifyClaim conversation claim -> do
    recordHistory
      session
      (Conversation.provider conversation)
      (Conversation.sessionId conversation)
      ("/prove " <> Claim.toText claim)
    runOperation
      session
      (verifyClaim session conversation claim)
      (session.post . App.VerificationFinished)
    pure True
  App.ChangeDirectory requested -> do
    current <- readIORef session.directory
    runOperation
      session
      (WorkDirectory.resolve current (Text.unpack requested))
      ( \resolved -> do
          traverse_ (writeIORef session.directory) resolved
          session.post (App.DirectoryChanged (Text.pack <$> resolved))
      )
    pure True
  App.Respond response -> answer session response >> pure True
  App.Cancel -> cancel session >> pure True
  App.Arm serial -> do
    Scope.fork
      session.scope
      (threadDelay armDelayMicroseconds >> session.post (App.Armed serial))
    pure True
  App.Quit -> pure False

performAll :: Session -> [App.Action] -> IO Bool
performAll session actions = and <$> traverse (perform session) actions

runUi :: Session -> Terminal -> TQueue App.Message -> IO ()
runUi session terminal messages = do
  size <- Terminal.size terminal
  directory <- readIORef session.directory
  let (model, actions) =
        App.start
          Provider.Claude
          (Text.pack directory)
          (Layout.Map (Parallel.map session.parallel))
          size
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

watchSignals :: IO ()
watchSignals = do
  received <- newEmptyMVar
  traverse_
    (\signal -> installHandler signal (Catch (void (tryPutMVar received ()))) Nothing)
    [sigTERM, sigHUP]
  takeMVar received

runApplication :: FilePath -> IO ()
runApplication chosen = do
  directory <- newIORef chosen
  messages <- newTQueueIO
  workers <- workerCount
  operation <- newIORef Operation.idle
  history <- historyEnabled
  lean <- newMVar Nothing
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
              , lean
              , directory
              }
      Scope.fork scope (Terminal.readEvents terminal post)
      race_ (runUi session terminal messages) watchSignals

usage :: Text
usage =
  AppInfo.name
    <> " "
    <> AppInfo.version
    <> " takes at most one argument, the directory to work in"
    <> " (default: HASKELL_AGENT_WORKDIR, then the current directory);"
    <> " run it in a terminal to open the interactive interface."

refuse :: Text -> IO a
refuse message = Text.hPutStrLn stderr message >> exitWith (ExitFailure 2)

requestedDirectory :: [String] -> IO (Maybe FilePath)
requestedDirectory = \case
  [] -> nonEmpty <$> lookupEnv "HASKELL_AGENT_WORKDIR"
  [path] | not (null path) && not ("-" `isPrefixOf` path) -> pure (Just path)
  _ -> refuse usage

workDirectory :: [String] -> IO FilePath
workDirectory arguments = do
  launched <- getCurrentDirectory
  requested <- requestedDirectory arguments
  case requested of
    Nothing -> pure launched
    Just path ->
      WorkDirectory.resolve launched path >>= either (refuse . Error.toMessage) pure

main :: IO ()
main = do
  directory <- getArgs >>= workDirectory
  interactive <- (&&) <$> queryTerminal stdInput <*> queryTerminal stdOutput
  unless interactive $ do
    Text.hPutStrLn stderr (AppInfo.name <> " needs an interactive terminal.")
    exitWith (ExitFailure 1)
  void (installHandler sigPIPE Ignore Nothing)
  runApplication directory
