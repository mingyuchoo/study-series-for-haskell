module Domain.User exposing (User, filterUsers, validateName)


type alias User =
    { id : Int, name : String }


validateName : String -> Result String String
validateName value =
    case String.trim value of
        "" ->
            Err "Please enter a name."

        name ->
            Ok name


filterUsers : String -> List User -> List User
filterUsers query users =
    let
        normalized =
            String.toLower (String.trim query)
    in
    List.filter
        (\user ->
            String.contains normalized (String.toLower user.name)
                || String.contains normalized (String.fromInt user.id)
        )
        users
