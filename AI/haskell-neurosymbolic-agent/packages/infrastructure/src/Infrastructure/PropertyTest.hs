module Infrastructure.PropertyTest
  ( make
  ) where

import Application.Roles.Checker qualified as Checker
import Application.Roles.Prober (Prober (Prober))
import Application.Roles.Prober qualified as Prober
import Control.Exception (IOException, bracket, finally, try)
import Data.ByteString qualified as ByteString
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Infrastructure.ProjectCheck qualified as ProjectCheck
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Reasoning.ProjectCheck (Run)
import Reasoning.PropertyTest (Program, Runner)
import Reasoning.PropertyTest qualified as PropertyTest
import System.Directory (removeFile)
import System.FilePath ((</>))
import System.IO (hClose)
import System.Posix.IO
  ( OpenFileFlags (creat, exclusive)
  , OpenMode (WriteOnly)
  , defaultFileFlags
  , fdToHandle
  , openFd
  )

place :: FilePath -> Program -> IO (Either Error ())
place path program = do
  written <-
    try $
      bracket
        ( openFd path WriteOnly defaultFileFlags {creat = Just 0o600, exclusive = True}
            >>= fdToHandle
        )
        hClose
        (`ByteString.hPut` encodeUtf8 (PropertyTest.programText program))
  pure $ case written of
    Right () -> Right ()
    Left (failure :: IOException) ->
      Left
        ( Error.InvalidInput
            ( "The property test could not be saved as "
                <> Text.pack path
                <> " ("
                <> Text.pack (show failure)
                <> "); an existing file is never overwritten"
            )
        )

discard :: FilePath -> IO ()
discard path = do
  removed <- try (removeFile path)
  pure (either (\(_ :: IOException) -> ()) id removed)

probe :: ProjectCheck.Settings -> Runner -> Program -> IO (Either Error Run)
probe settings runner program = do
  placed <- place path program
  case placed of
    Left failure -> pure (Left failure)
    Right () ->
      (ProjectCheck.make settings).run (PropertyTest.invocation runner) `finally` discard path
  where
    path = settings.cwd </> Text.unpack (PropertyTest.fileName runner)

make :: ProjectCheck.Settings -> Prober IO
make settings = Prober {run = probe settings}
