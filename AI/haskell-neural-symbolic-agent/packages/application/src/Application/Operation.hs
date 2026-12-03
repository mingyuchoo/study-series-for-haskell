module Application.Operation
  ( Operation (..)
  , Input (..)
  , Release (..)
  , idle
  , step
  ) where

data Operation cancel answer
  = Idle
  | Running {cancel :: cancel}
  | Asking {cancel :: cancel, answer :: answer}
  deriving stock (Eq, Show)

data Input cancel answer
  = Started cancel
  | Asked answer
  | Answered
  | Cancelled
  | Finished
  deriving stock (Eq, Show)

data Release cancel answer
  = None
  | Cancel cancel
  | Answer answer
  deriving stock (Eq, Show)

idle :: Operation cancel answer
idle = Idle

step
  :: Operation cancel answer
  -> Input cancel answer
  -> (Operation cancel answer, Release cancel answer)
step state event = case (state, event) of
  (_, Started cancel) -> (Running {cancel}, None)
  (Running {cancel}, Asked answer) -> (Asking {cancel, answer}, None)
  (Asking {cancel}, Asked answer) -> (Asking {cancel, answer}, None)
  (Asking {cancel, answer}, Answered) -> (Running {cancel}, Answer answer)
  (Running {cancel}, Cancelled) -> (Idle, Cancel cancel)
  (Asking {cancel}, Cancelled) -> (Idle, Cancel cancel)
  (_, Finished) -> (Idle, None)
  (Idle, Asked _) -> (state, None)
  (Idle, Answered) -> (state, None)
  (Idle, Cancelled) -> (state, None)
  (Running {}, Answered) -> (state, None)
