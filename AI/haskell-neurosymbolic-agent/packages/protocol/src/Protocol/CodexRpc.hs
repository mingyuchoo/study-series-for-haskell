module Protocol.CodexRpc
  ( CodexRpc
  , maxPending
  , empty
  , request
  , defer
  , take
  , discard
  ) where

import Data.Aeson (Value)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.CodexProtocol (Call)
import Protocol.CodexProtocol qualified as Codex
import Prelude hiding (take)

data CodexRpc = CodexRpc
  { lastId :: Int
  , front :: [Call]
  , back :: [Call]
  , size :: Int
  }
  deriving stock (Eq, Show)

maxPending :: Int
maxPending = 1024

empty :: CodexRpc
empty = CodexRpc {lastId = 0, front = [], back = [], size = 0}

request :: CodexRpc -> Call -> (CodexRpc, Int, Value)
request book call = (book {lastId = next}, next, Codex.request next call)
  where
    next = book.lastId + 1

defer :: CodexRpc -> Call -> Either Error CodexRpc
defer book call
  | book.size >= maxPending =
      Left (Error.ProtocolViolation "too many notifications before RPC response")
  | otherwise = Right book {back = call : book.back, size = book.size + 1}

take :: CodexRpc -> Maybe (Call, CodexRpc)
take book = case book.front of
  call : rest -> Just (call, book {front = rest, size = book.size - 1})
  [] -> case reverse book.back of
    [] -> Nothing
    call : rest -> Just (call, book {front = rest, back = [], size = book.size - 1})

discard :: CodexRpc -> CodexRpc
discard book = book {front = [], back = [], size = 0}
