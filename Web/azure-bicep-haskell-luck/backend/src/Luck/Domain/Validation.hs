module Luck.Domain.Validation
    ( validateSignup
    ) where

import qualified Data.Text       as T
import           Luck.Error      (DomainError (..))
import           Luck.Types.Auth (SignupReq (..))

validateSignup :: SignupReq -> Either DomainError ()
validateSignup SignupReq {..}
  | T.null (T.strip srDisplayName) = Left (ValidationError "이름을 입력하세요.")
  | not (T.isInfixOf "@" srEmail) = Left (ValidationError "올바른 이메일을 입력하세요.")
  | T.length srPassword < 6 = Left (ValidationError "비밀번호는 6자 이상이어야 합니다.")
  | otherwise = Right ()
