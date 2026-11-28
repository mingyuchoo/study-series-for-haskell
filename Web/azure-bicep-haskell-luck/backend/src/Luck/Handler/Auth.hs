{-# LANGUAGE RecordWildCards #-}

module Luck.Handler.Auth
    ( loginH
    , logoutH
    , signupRequestH
    , signupVerifyH
    ) where

import           Control.Monad                 (when)
import           Control.Monad.Except          (throwError)
import           Control.Monad.IO.Class        (liftIO)
import           Control.Monad.Reader          (ask)
import qualified Data.Text                     as T
import           Data.Time                     (addUTCTime, getCurrentTime)
import           Data.UUID.V4                  (nextRandom)
import           Luck.App                      (AppEnv (..), AppM)
import           Luck.Auth                     (genVerificationCode, hashPassword, issueToken, verifyPassword)
import           Luck.Config                   (Config (..))
import           Luck.Domain.Admin             (AdminGrant (..), adminGrant)
import           Luck.Email                    (sendVerificationCode)
import           Luck.Domain.Validation        (validateSignup)
import           Luck.Error                    (DomainError (..))
import           Luck.Handler.Util             (liftEither, runDB)
import           Luck.Repository.User          (UserRow (..), getUserByEmail, insertUser)
import           Luck.Repository.Verification
    ( VerificationRow (..)
    , consumeVerificationAttempt
    , deleteVerification
    , getVerification
    , upsertVerification
    )
import           Luck.Types.Auth
    ( AuthResp (..)
    , AuthUser (..)
    , LoginReq (..)
    , SignupReq (..)
    , VerifyReq (..)
    )
import           Luck.Types.Common             (MessageResp (..))
import           Luck.Web.Dto                  (userRowToDTO)
import           Luck.Web.Error                (toServerError)

verificationTtlSeconds :: Num a => a
verificationTtlSeconds = 15 * 60

maxVerifyAttempts :: Int
maxVerifyAttempts = 5

signupRequestH :: SignupReq -> AppM MessageResp
signupRequestH req@SignupReq {..} = do
  liftEither (validateSignup req)
  let email = T.strip srEmail
  ensureEmailAvailable email
  pwHash <- hashOrFail srPassword
  code <- liftIO genVerificationCode
  expiresAt <- addUTCTime verificationTtlSeconds <$> liftIO getCurrentTime
  runDB (\p -> upsertVerification p email pwHash srDisplayName code expiresAt)
  sendCodeOrFail email srDisplayName code
  pure (MessageResp "인증번호를 이메일로 발송했습니다. 메일함(스팸함 포함)을 확인하고 6자리 번호를 입력하세요.")

ensureEmailAvailable :: T.Text -> AppM ()
ensureEmailAvailable email = do
  existing <- runDB (\p -> getUserByEmail p email)
  case existing of
    Just _  -> throwError (toServerError EmailTaken)
    Nothing -> pure ()

hashOrFail :: T.Text -> AppM T.Text
hashOrFail pw = do
  mh <- liftIO (hashPassword pw)
  maybe (throwError (toServerError (InternalError "비밀번호 처리 중 오류가 발생했습니다."))) pure mh

sendCodeOrFail :: T.Text -> T.Text -> T.Text -> AppM ()
sendCodeOrFail email displayName code = do
  sender <- envEmail <$> ask
  sent <- liftIO (sendVerificationCode sender email displayName code)
  case sent of
    Right () -> pure ()
    Left e -> do
      liftIO $
        putStrLn ("[SIGNUP] email send failed for " <> T.unpack email <> ": " <> T.unpack e)
      throwError (toServerError (InternalError "인증번호 이메일 발송에 실패했습니다. 잠시 후 다시 시도해 주세요."))

signupVerifyH :: VerifyReq -> AppM AuthResp
signupVerifyH VerifyReq {..} = do
  let email = T.strip veEmail
      badCode = ValidationError "인증번호가 올바르지 않거나 만료되었습니다."
      lockedErr = TooManyAttempts "인증번호 확인 시도가 너무 많습니다. 인증번호를 다시 요청해 주세요."
  mrow <- runDB (\p -> consumeVerificationAttempt p email maxVerifyAttempts)
  row <-
    case mrow of
      Just r -> pure r
      Nothing -> do
        stillPending <- runDB (\p -> getVerification p email)
        case stillPending of
          Just _ -> do
            liftIO $ putStrLn ("[VERIFY] locked (max attempts) for " <> T.unpack email)
            throwError (toServerError lockedErr)
          Nothing -> do
            liftIO $ putStrLn ("[VERIFY] no pending row for " <> T.unpack email)
            throwError (toServerError badCode)
  now <- liftIO getCurrentTime
  let codeMismatch = vrCode row /= T.strip veCode
      expired = vrExpiresAt row < now
  when (codeMismatch || expired) $ do
    liftIO $
      putStrLn
        ("[VERIFY] reject for "
           <> T.unpack email
           <> (if codeMismatch then " codeMismatch" else "")
           <> (if expired then " expired" else ""))
    throwError (toServerError badCode)
  uid <- liftIO nextRandom
  admins <- cfgAdminEmails . envConfig <$> ask
  let grant = adminGrant admins (vrEmail row)
  inserted <-
    liftEither
      =<< runDB
        (\p -> insertUser p uid (vrEmail row) (vrPasswordHash row) (vrDisplayName row) (agExplicit grant) (agFirstUserFallback grant))
  runDB (\p -> deleteVerification p email)
  mkAuthResp inserted

loginH :: LoginReq -> AppM AuthResp
loginH LoginReq {..} = do
  mrow <- runDB (\p -> getUserByEmail p lrEmail)
  case mrow of
    Just row | verifyPassword lrPassword (urPasswordHash row) -> mkAuthResp row
    _ -> throwError (toServerError InvalidCredentials)

logoutH :: AppM MessageResp
logoutH = pure (MessageResp "로그아웃되었습니다. 클라이언트에서 토큰을 삭제하세요.")

mkAuthResp :: UserRow -> AppM AuthResp
mkAuthResp row = do
  env <- ask
  let au = AuthUser (urId row) (urEmail row)
  mtok <- liftIO (issueToken (envJwt env) au)
  tok <- maybe (throwError (toServerError TokenFailure)) pure mtok
  pure (AuthResp tok (userRowToDTO row))
