module Application.Identity.Authentication
  ( AuthService (..)
  , AuthenticationRoles (..)
  , mkAuthService
  ) where

import Application.Clock (Clock (..))
import Application.Identity.Roles
  ( AccountRegistry (..)
  , PasswordHasher (..)
  , SessionRegistry (..)
  , TokenIssuer (..)
  )

import Domain.Identity.Credentials
  ( AuthError
  , AuthUser (..)
  , Credential (..)
  , LoginInput (..)
  , NewAccount (..)
  , RegisterInput (..)
  , Salt (..)
  , SessionToken (..)
  , StoredCredential (..)
  )
import Domain.Identity.Registration
  ( Registration (..)
  , RegistrationEvent (..)
  , advanceRegistration
  , beginRegistration
  )
import Domain.Identity.SignIn
  ( SignIn (..)
  , SignInEvent (..)
  , advanceSignIn
  , beginSignIn
  )

data AuthenticationRoles = AuthenticationRoles
  { accountRegistry :: !AccountRegistry
  , sessionRegistry :: !SessionRegistry
  , passwordHasher :: !PasswordHasher
  , tokenIssuer :: !TokenIssuer
  , authClock :: !Clock
  }

data AuthService = AuthService
  { registerUser :: RegisterInput -> IO (Either AuthError (AuthUser, SessionToken))
  , loginUser :: LoginInput -> IO (Either AuthError (AuthUser, SessionToken))
  , authenticateToken :: SessionToken -> IO (Maybe AuthUser)
  , logoutToken :: SessionToken -> IO ()
  }

mkAuthService :: AuthenticationRoles -> AuthService
mkAuthService roles =
  AuthService
    { registerUser = settleRegistration roles . beginRegistration
    , loginUser = settleSignIn roles . beginSignIn
    , authenticateToken = resolveSession (sessionRegistry roles)
    , logoutToken = closeSession (sessionRegistry roles)
    }

settleRegistration
  :: AuthenticationRoles -> Registration -> IO (Either AuthError (AuthUser, SessionToken))
settleRegistration roles registration =
  case registration of
    AwaitingAccount input ->
      openAccountFor roles input >>= settleRegistration roles . advanceRegistration registration
    Registered user -> Right <$> startSession roles user
    RegistrationRejected err -> pure (Left err)

openAccountFor :: AuthenticationRoles -> RegisterInput -> IO RegistrationEvent
openAccountFor roles input = do
  salt <- Salt <$> issueToken (tokenIssuer roles)
  openedAt <- currentTimestamp (authClock roles)
  let credential =
        Credential
          { credentialSalt = salt
          , credentialHash = derivePasswordHash (passwordHasher roles) salt (registerPassword input)
          }
  opened <-
    openAccount
      (accountRegistry roles)
      NewAccount
        { newAccountName = registerName input
        , newAccountEmail = registerEmail input
        , newAccountCredential = credential
        , newAccountOpenedAt = openedAt
        }
  pure (either (const EmailTaken) AccountOpened opened)

settleSignIn
  :: AuthenticationRoles -> SignIn -> IO (Either AuthError (AuthUser, SessionToken))
settleSignIn roles signIn =
  case signIn of
    AwaitingCredential login -> do
      found <- findCredential (accountRegistry roles) (loginEmail login)
      settleSignIn roles (advanceSignIn signIn (maybe CredentialMissing CredentialFound found))
    AwaitingVerification login stored ->
      settleSignIn roles (advanceSignIn signIn (verifyPassword roles login stored))
    SignedIn user -> Right <$> startSession roles user
    SignInRejected err -> pure (Left err)

verifyPassword :: AuthenticationRoles -> LoginInput -> StoredCredential -> SignInEvent
verifyPassword roles login stored
  | matchesPassword (passwordHasher roles) (storedSecret stored) (loginPassword login) =
      PasswordAccepted
  | otherwise = PasswordRejected

startSession :: AuthenticationRoles -> AuthUser -> IO (AuthUser, SessionToken)
startSession roles user = do
  token <- SessionToken <$> issueToken (tokenIssuer roles)
  openedAt <- currentTimestamp (authClock roles)
  openSession (sessionRegistry roles) token (authUserId user) openedAt
  pure (user, token)
