module Domain.Task exposing (Status(..), Task, TaskEvent(..), applyEvent, statuses, titleError)

{-| 서버와 같은 규칙을 화면 쪽에서 다시 씁니다. 최종 판단은 서버가 합니다.
-}


type Status
    = Todo
    | Doing
    | Done


statuses : List Status
statuses =
    [ Todo, Doing, Done ]


type alias Task =
    { id : String
    , title : String
    , status : Status
    , createdBy : String

    -- 유닉스 시각(초)
    , createdAt : Int
    , version : Int
    }


type TaskEvent
    = Snapshot (List Task)
    | Saved Task
    | Deleted String


maxTitleLength : Int
maxTitleLength =
    100


{-| 빠른 안내용입니다. String.length는 UTF-16 단위로 세므로 글자 목록의 길이를 씁니다.
-}
titleError : String -> Maybe String
titleError raw =
    let
        length =
            List.length (String.toList (String.trim raw))
    in
    if length == 0 then
        Just "제목을 입력해 주세요"

    else if length > maxTitleLength then
        Just ("제목은 " ++ String.fromInt maxTitleLength ++ "자 이하여야 합니다 (현재 " ++ String.fromInt length ++ "자)")

    else
        Nothing


{-| 이미 더 새로운 버전을 갖고 있으면 늦게 도착한 이벤트를 무시합니다.
-}
applyEvent : TaskEvent -> List Task -> List Task
applyEvent event tasks =
    case event of
        Snapshot all ->
            all

        Deleted id ->
            List.filter (\task -> task.id /= id) tasks

        Saved saved ->
            if List.any (\task -> task.id == saved.id) tasks then
                List.map
                    (\task ->
                        if task.id == saved.id && task.version < saved.version then
                            saved

                        else
                            task
                    )
                    tasks

            else
                tasks ++ [ saved ]
