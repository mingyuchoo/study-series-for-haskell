{-| 순수 도메인. 같은 입력에는 항상 같은 결과를 돌려줍니다. 현재 시각이나 새 ID처럼
외부에서 오는 값은 모두 인자로 받습니다.
-}
module Taskboard.Domain (module X) where

import Taskboard.Domain.Decision as X
import Taskboard.Domain.Session as X
import Taskboard.Domain.Task as X
