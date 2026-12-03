module Infrastructure.ClaudeCli
  ( runToCompletion
  , readStatus
  ) where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), except, runExceptT)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Text (Text)
import Identity.AuthStatus (AuthStatus)
import Infrastructure.LineChannel (LineChannel)
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Process qualified as Process
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.Scope (Scope)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.ClaudeProtocol qualified as Claude
import Protocol.JsonLine qualified as JsonLine

maxOutputBytes :: Int
maxOutputBytes = JsonLine.maxBytes

collectStdout :: LineChannel -> IO (Either Error ByteString)
collectStdout channel = collect [] 0
  where
    collect held size = do
      item <- LineChannel.next channel
      case item of
        LineChannel.Line LineChannel.Stdout line
          | grown > maxOutputBytes ->
              pure (Left (Error.ProtocolViolation "Claude response is too large"))
          | otherwise -> collect ("\n" : line : held) grown
          where
            grown = size + ByteString.length line + 1
        LineChannel.Line LineChannel.Stderr _ -> collect held size
        LineChannel.Closed LineChannel.Stderr -> collect held size
        LineChannel.Closed LineChannel.Stdout -> pure (Right (ByteString.concat (reverse held)))
        LineChannel.Failed failure -> pure (Left failure)

runToCompletion
  :: RuntimeContext -> Scope -> [Text] -> IO (Either Error (ByteString, Int))
runToCompletion context scope arguments = runExceptT $ do
  process <- ExceptT (RuntimeContext.spawn context scope arguments)
  lift (Process.closeStdin process)
  channel <- lift (LineChannel.start scope JsonLine.maxBytes (const False) process)
  output <- ExceptT (collectStdout channel)
  exitCode <- ExceptT (Process.awaitExit process)
  pure (output, exitCode)

readStatus :: RuntimeContext -> Scope -> IO (Either Error AuthStatus)
readStatus context scope = runExceptT $ do
  (output, exitCode) <- ExceptT (runToCompletion context scope Claude.statusArguments)
  except (Claude.parseAuthStatus output exitCode)
