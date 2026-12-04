{-@ LIQUID "--no-totality" @-}
module Chat.Turn
  ( Turn (..)
  , Signal (..)
  , start
  , step
  , run
  , outcome
  ) where

import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.ToolActivity (ToolActivity)

data Turn
  = Streaming {sessionId :: Maybe Text, chunks :: [Text], streamed :: Bool}
  | Completed Completion
  | Failed Error
  deriving stock (Eq, Show)

{-@ data Signal
      = SessionOpened {opened :: Text}
      | TextStreamed {delta :: Text}
      | ToolReported {tool :: ToolActivity}
      | Finished {closed :: Text, summary :: Maybe Text}
      | Broke {failure :: Error}
  @-}
data Signal
  = SessionOpened Text
  | TextStreamed Text
  | ToolReported ToolActivity
  | Finished {sessionId :: Text, summary :: Maybe Text}
  | Broke Error
  deriving stock (Eq, Show)

start :: Turn
start = Streaming {sessionId = Nothing, chunks = [], streamed = False}

finish :: [Text] -> Bool -> Text -> Maybe Text -> (Turn, [Event])
finish chunks streamed sessionId summary = case (streamed, summary) of
  (False, Just text) ->
    (Completed Completion {Completion.sessionId, text}, [Event.Text text])
  _ ->
    ( Completed Completion {Completion.sessionId, text = Text.concat (reverse chunks)}
    , []
    )

{-@ measure concluded :: Turn -> Bool
      concluded (Streaming session chunks streamed) = false
      concluded (Completed completion) = true
      concluded (Failed failure) = true
  @-}

{-@ step :: state:Turn -> Signal -> ({v:Turn | concluded state => v == state}, [Event]) @-}
step :: Turn -> Signal -> (Turn, [Event])
step state signal = case (state, signal) of
  (Completed _, _) -> (state, [])
  (Failed _, _) -> (state, [])
  (Streaming {}, Broke failure) -> (Failed failure, [])
  (Streaming {chunks, streamed}, SessionOpened identifier) ->
    ( Streaming {sessionId = Just identifier, chunks, streamed}
    , [Event.Session identifier]
    )
  (Streaming {sessionId, chunks}, TextStreamed delta) ->
    ( Streaming {sessionId, chunks = delta : chunks, streamed = True}
    , [Event.Text delta]
    )
  (Streaming {}, ToolReported tool) -> (state, [Event.Tool tool])
  (Streaming {chunks, streamed}, Finished {sessionId, summary}) ->
    finish chunks streamed sessionId summary

run :: Turn -> [Signal] -> (Turn, [Event])
run initial signals = (final, reverse emitted)
  where
    (final, emitted) = foldl' advance (initial, []) signals
    advance (state, events) signal =
      let (next, new) = step state signal
       in (next, reverse new <> events)

outcome :: Turn -> Maybe (Either Error Completion)
outcome = \case
  Completed completion -> Just (Right completion)
  Failed failure -> Just (Left failure)
  Streaming {} -> Nothing
