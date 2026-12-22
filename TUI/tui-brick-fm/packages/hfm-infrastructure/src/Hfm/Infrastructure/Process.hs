{-# LANGUAGE CPP #-}

module Hfm.Infrastructure.Process
  ( editFile
  , runCommand
  ) where

import Control.Exception (AsyncException (UserInterrupt), catchJust)
import Control.Monad (unless)

import Data.Maybe (catMaybes)
import Data.Text qualified as T

import System.Directory (doesFileExist)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.Process (CreateProcess (..), proc, waitForProcess, withCreateProcess)
#if defined(mingw32_HOST_OS)
import System.FilePath ((</>))
import System.Win32.Info (getSystemDirectory)
#else
import System.Process qualified as Process
#endif

editFile :: Maybe FilePath -> FilePath -> FilePath -> IO Int
editFile preferred cwd path = do
  exists <- doesFileExist path
  unless exists $ ioError (userError "편집할 일반 파일이 없습니다")
  visual <- lookupEnv "VISUAL"
  editor <- lookupEnv "EDITOR"
  let configured = filter (not . null) (catMaybes [preferred, visual, editor])
  executable <- case configured of
    first : _ -> pure first
    []        -> defaultEditor
  execute cwd (proc executable [path])

defaultEditor :: IO FilePath
#if defined(mingw32_HOST_OS)
defaultEditor = systemProgram "notepad.exe"

-- | Windows looks for bare program names in the current directory before the
-- system directory, so a downloaded folder could supply its own powershell.exe.
systemProgram :: FilePath -> IO FilePath
systemProgram name = (</> name) <$> getSystemDirectory
#else
defaultEditor = pure "vi"
#endif

runCommand :: FilePath -> T.Text -> IO Int
runCommand cwd command
  | T.null (T.strip command) || T.any (== '\0') command = ioError (userError "유효한 명령어를 입력하세요")
#if defined(mingw32_HOST_OS)
  | otherwise = do
      powershell <- systemProgram ("WindowsPowerShell" </> "v1.0" </> "powershell.exe")
      execute cwd (proc powershell ["-NoLogo", "-NoProfile", "-Command", T.unpack command])
#else
  | otherwise = execute cwd (Process.shell (T.unpack command))
#endif

execute :: FilePath -> CreateProcess -> IO Int
execute cwd process = catchJust interrupted
  (withCreateProcess (process { cwd = Just cwd, delegate_ctlc = True }) $ \_ _ _ handle -> do
    result <- waitForProcess handle
    pure $ case result of
      ExitSuccess      -> 0
      ExitFailure code -> code)
  (const (pure 130))
  where
    interrupted UserInterrupt = Just ()
    interrupted _             = Nothing
