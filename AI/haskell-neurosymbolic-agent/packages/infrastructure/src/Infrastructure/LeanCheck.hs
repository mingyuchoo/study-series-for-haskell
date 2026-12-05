module Infrastructure.LeanCheck
  ( Settings (..)
  , Isolation (..)
  , LeanCheck
  , defaultSettings
  , withProject
  , prepare
  , isolation
  , elaborate
  , verifier
  ) where

import Application.Roles.Verifier (Verifier (Verifier))
import Application.Roles.Verifier qualified as Verifier
import Control.Exception (IOException, try)
import Control.Monad (filterM, unless, void)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT)
import Data.Bifunctor (bimap, first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Foldable (find)
import Data.List (sort)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient, encodeUtf8)
import Infrastructure.Executable qualified as Executable
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Operation qualified as Operation
import Infrastructure.Process qualified as Process
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.Bubblewrap (Confinement (Confinement))
import Protocol.Bubblewrap qualified as Bubblewrap
import Protocol.JsonLine qualified as JsonLine
import Protocol.LeanProtocol qualified as Lean
import Reasoning.Diagnostic (Diagnostic)
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry (Inquiry)
import Reasoning.Library (Library)
import Reasoning.Report (Report)
import System.Directory
  ( canonicalizePath
  , createDirectoryIfMissing
  , doesDirectoryExist
  , doesFileExist
  , listDirectory
  )
import System.Environment (getEnvironment)
import System.FilePath (takeDirectory, (</>))
import System.Posix.Files (setFileMode)

data Settings = Settings
  { executable :: String
  , sandbox :: Maybe String
  , root :: FilePath
  , timeout :: Double
  , memoryMegabytes :: Int
  , project :: Maybe FilePath
  , imports :: [Library]
  }
  deriving stock (Eq, Show)

data Isolation
  = Confined
  | Unconfined Text
  deriving stock (Eq, Show)

data Launcher = Launcher
  { program :: FilePath
  , prefix :: [Text]
  }

data LeanCheck = LeanCheck
  { settings :: Settings
  , launcher :: Launcher
  , workDirectory :: FilePath
  , environment :: [(String, String)]
  , isolation :: Isolation
  }

defaultSettings :: FilePath -> Settings
defaultSettings root =
  Settings
    { executable = "lean"
    , sandbox = Just "bwrap"
    , root
    , timeout = 30
    , memoryMegabytes = 2048
    , project = Nothing
    , imports = []
    }

withProject :: FilePath -> [Library] -> Settings -> Settings
withProject project imports settings =
  settings {project = Just project, imports, timeout = 120, memoryMegabytes = 16384}

setupSeconds :: Double
setupSeconds = 10

maxOutputBytes :: Int
maxOutputBytes = JsonLine.maxBytes

describe :: Error -> Error
describe = \case
  Error.RuntimeNotFound name -> Error.VerifierNotFound name
  Error.RuntimeStartFailed reason -> Error.VerifierFailed reason
  Error.ProtocolViolation reason -> Error.VerifierFailed reason
  Error.ProcessTerminated -> Error.VerifierFailed "Lean was terminated by a signal"
  failure -> failure

collect :: LineChannel -> IO (Either Error [ByteString])
collect channel = gather [] 0
  where
    gather held size = do
      item <- LineChannel.next channel
      case item of
        LineChannel.Line LineChannel.Stdout line
          | grown > maxOutputBytes -> pure (Left (Error.VerifierFailed "Lean printed too much"))
          | otherwise -> gather (line : held) grown
          where
            grown = size + ByteString.length line + 1
        LineChannel.Line LineChannel.Stderr _ -> gather held size
        LineChannel.Closed LineChannel.Stderr -> gather held size
        LineChannel.Closed LineChannel.Stdout -> pure (Right (reverse held))
        LineChannel.Failed failure -> pure (Left failure)

exchange :: Double -> Process.Spec -> ByteString -> IO (Either Error ([ByteString], Int))
exchange seconds description input =
  fmap (first describe) . Operation.run seconds $ \scope -> runExceptT $ do
    process <- ExceptT (Process.spawn scope description)
    channel <- lift (LineChannel.start scope JsonLine.maxBytes (const False) process)
    lift (void (Process.write process input))
    lift (Process.closeStdin process)
    output <- ExceptT (collect channel)
    status <- ExceptT (Process.awaitExit process)
    pure (output, status)

command :: Launcher -> FilePath -> [(String, String)] -> [Text] -> Process.Spec
command launcher cwd environment arguments =
  Process.Spec
    { executable = launcher.program
    , arguments = map Text.unpack (launcher.prefix <> arguments)
    , cwd
    , environment
    }

direct :: FilePath -> Launcher
direct program = Launcher {program, prefix = []}

privateDirectory :: FilePath -> IO (Either Error FilePath)
privateDirectory path = do
  created <- try (createDirectoryIfMissing True path >> setFileMode path 0o700)
  pure
    ( bimap
        (\(failure :: IOException) -> Error.VerifierFailed (Text.pack (show failure)))
        (const path)
        created
    )

installation :: FilePath -> FilePath -> [(String, String)] -> IO (Maybe FilePath)
installation located cwd environment = do
  answered <-
    exchange setupSeconds (command (direct located) cwd environment ["--print-prefix"]) ""
  case answered of
    Right (output, 0)
      | Just line <- find (not . JsonLine.isBlank) output -> do
          let directory = Text.unpack (Text.strip (decodeUtf8Lenient line))
          select directory <$> doesFileExist (directory </> "bin" </> "lean")
    _ -> pure Nothing
  where
    select directory found
      | found = Just directory
      | otherwise = Nothing

confined :: FilePath -> [FilePath] -> [FilePath] -> FilePath -> Launcher
confined bubblewrap hidden visible binary =
  Launcher
    { program = bubblewrap
    , prefix =
        Bubblewrap.arguments
          Confinement {hidden = map Text.pack hidden, visible = map Text.pack visible}
          (Text.pack binary)
          []
    }

confine
  :: Settings
  -> FilePath
  -> [FilePath]
  -> FilePath
  -> [(String, String)]
  -> IO (Either Error (Launcher, Isolation))
confine settings binary visible cwd environment = case settings.sandbox of
  Nothing -> pure (Right (direct binary, Unconfined "sandboxing is turned off"))
  Just name -> Executable.resolve environment name >>= either (const missing) attempt
    where
      refused reason =
        Left
          ( Error.VerifierFailed
              ( Text.pack name
                  <> " "
                  <> reason
                  <> ", and Lean is not run without a sandbox. Install bubblewrap, or set "
                  <> "HASKELL_AGENT_SANDBOX=off to run it unconfined"
              )
          )
      missing = pure (refused "was not found")
      attempt bubblewrap = do
        hidden <-
          filterM
            doesDirectoryExist
            (map Text.unpack (Bubblewrap.candidates (Text.pack <$> lookup "HOME" environment)))
        let launcher = confined bubblewrap hidden visible binary
        started <- exchange setupSeconds (command launcher cwd environment ["--version"]) ""
        pure $ case started of
          Right (_, 0) -> Right (launcher, Confined)
          _ -> refused "could not start a sandbox"

data Workspace = Workspace
  { directory :: FilePath
  , libraries :: [FilePath]
  }

packagesOf :: FilePath -> IO [FilePath]
packagesOf directory = do
  listed <- try (listDirectory (directory </> ".lake" </> "packages"))
  pure (either (\(_ :: IOException) -> []) (sort . filter (notElem ':')) listed)

workspace :: FilePath -> IO (Either Error Workspace)
workspace project = do
  resolved <- try (canonicalizePath project)
  case resolved of
    Left (_ :: IOException) -> pure (Left (missing project))
    Right directory -> do
      packages <- packagesOf directory
      libraries <-
        filterM
          doesDirectoryExist
          ( map
              Text.unpack
              (Lean.libraryDirectories (Text.pack directory) (map Text.pack packages))
          )
      pure (admit directory libraries)
  where
    admit directory libraries
      | null libraries || ':' `elem` directory = Left (missing directory)
      | otherwise = Right Workspace {directory, libraries}
    missing path =
      Error.VerifierFailed
        ("no built Lean libraries were found in " <> Text.pack path <> "; build that project first")

searchPath :: [FilePath] -> [(String, String)]
searchPath = \case
  [] -> []
  libraries -> [bimap Text.unpack Text.unpack (Lean.searchPath (map Text.pack libraries))]

load :: LeanCheck -> IO (Either Error ())
load lean
  | null lean.settings.imports = pure (Right ())
  | otherwise = do
      elaborated <- elaborate lean (Lean.preamble lean.settings.imports)
      pure $ case elaborated of
        Left Error.TimedOut -> Left (Error.VerifierFailed "Lean did not load the imported modules in time")
        Left failure -> Left failure
        Right diagnostics ->
          maybe
            (Right ())
            (Left . Error.VerifierFailed . Text.takeWhile (/= '\n') . (.message))
            (find (\found -> found.severity == Diagnostic.Failure) diagnostics)

prepare :: Settings -> IO (Either Error LeanCheck)
prepare settings = runExceptT $ do
  inherited <- lift getEnvironment
  let reduced =
        map (bimap Text.unpack Text.unpack) $
          Lean.environment (map (bimap Text.pack Text.pack) inherited)
  located <- ExceptT (first describe <$> Executable.resolve reduced settings.executable)
  workDirectory <- ExceptT (privateDirectory (settings.root </> "lean"))
  found <- traverse (ExceptT . workspace) settings.project
  unless (null settings.imports || not (null found)) $
    ExceptT
      (pure (Left (Error.VerifierFailed "modules can be imported only from a Lean project")))
  installed <-
    lift (installation located (maybe workDirectory (.directory) found) reduced)
  let binary = maybe located (\directory -> directory </> "bin" </> "lean") installed
      libraries = maybe [] (.libraries) found
      environment = reduced <> searchPath libraries
      visible = fromMaybe (takeDirectory located) installed : libraries
  (launcher, shield) <- ExceptT (confine settings binary visible workDirectory environment)
  let lean = LeanCheck {settings, launcher, workDirectory, environment, isolation = shield}
  ExceptT (load lean)
  pure lean

isolation :: LeanCheck -> Isolation
isolation lean = lean.isolation

decodeLine :: ByteString -> Either Error Diagnostic
decodeLine line =
  first
    (const (Error.VerifierFailed "Lean printed a line that is not a message"))
    (JsonLine.decode line)
    >>= Lean.decode

elaborate :: LeanCheck -> Text -> IO (Either Error [Diagnostic])
elaborate lean source = do
  answered <-
    exchange
      lean.settings.timeout
      ( command
          lean.launcher
          lean.workDirectory
          lean.environment
          (Lean.arguments lean.settings.memoryMegabytes)
      )
      (encodeUtf8 source)
  pure $ case answered of
    Left failure -> Left failure
    Right (output, status)
      | status `elem` [0, 1] -> traverse decodeLine (filter (not . JsonLine.isBlank) output)
      | otherwise ->
          Left (Error.VerifierFailed ("Lean exited with status " <> Text.pack (show status)))

check :: LeanCheck -> Inquiry -> IO (Either Error Report)
check lean inquiry = do
  elaborated <- elaborate lean source.text
  pure $ case elaborated of
    Left Error.TimedOut -> Right (Lean.unfinished (round lean.settings.timeout))
    Left failure -> Left failure
    Right diagnostics -> Right (Lean.report source diagnostics)
  where
    source = Lean.assemble lean.settings.imports inquiry

verifier :: LeanCheck -> Verifier IO
verifier lean = Verifier {name = "Lean", libraries = lean.settings.imports, check = check lean}
