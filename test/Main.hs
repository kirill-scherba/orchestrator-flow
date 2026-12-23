{-# LANGUAGE OverloadedStrings #-}
module Main where

import Control.Monad (unless)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import Data.Either (isLeft)
import qualified Data.Text.IO as T
import Flow.Parser (parseFlow)
import qualified Flow.Graph as G
import Flow.Format (formatFlow)
import Flow.Decode (decodeFlow)
import Data.Text.Encoding (decodeUtf8)
import qualified Data.Text as Text
import Flow.Encode (encodeFlow, environmentNames)
import qualified Data.Aeson as JSON
import qualified Data.ByteString.Lazy.Char8 as Bytes
import Flow.Validate (renderIssue, validate)
import Data.List (isInfixOf)
import qualified Flow.AST as F
import Outline (outline)
import System.Exit (die)
import Test.QuickCheck

assertEqual :: String -> String -> String -> IO ()
assertEqual name expected actual =
    unless (actual == expected) (die (name ++ ": got " ++ show actual))

main :: IO ()
main = do
    setLocaleEncoding utf8
    testAST
    testParser
    testValidator
    testEncoder
    testDecoder
    testGraph
    testFormat
    assertEqual "empty" "" (outline "# Notes\n\n")
    assertEqual "metadata" "" (outline "defaults:\n    retry 0\nconst A = \"x:\"\n")
    assertEqual "CRLF" "Ready:\n    a: x -> Done\n"
        (outline "Ready:\r\n    # Hidden:\r\n    a: x -> Done\r\n        prompt $A\r\n")
    let documented = "Ready:\n    ## Plan: first step\n    ##\n    ## Save it\n    disabled a: x -> Done\n"
    assertEqual "multiline description" documented (outline documented)
    assertEqual "detached descriptions" "Ready:\n    a: x -> Done\n"
        (outline "Ready:\n    ## Detached\n\n    ## Hidden\n    # Break\n    a: x -> Done\n    ## Orphan\n")
    let rule = "Ready:\n    developer: plan/approved -> InProgress\n"
    result <- quickCheckResult $ \(PrintableString value) ->
        outline (rule ++ "        prompt " ++ show value ++ "\n") == rule
    unless (isSuccess result) (die "A field changed the outline")

testAST :: IO ()
testAST = do
    let at = F.At (F.Span 0 1)
        agent = at (F.Agent (F.Literal "architect"))
        merge = at (F.Type (F.Literal "merge"))
        bridge = Just (F.Literal "bridge")
        progress = at (F.Alias "InProgress")
        review = at (F.Alias "InReview")
        start = at (F.OnStart (F.SetStatus progress))
        task = F.Scenario "task_maker" False Nothing
            (F.Transition [at (F.Required "plan/improve"), at (F.Forbidden "plan/approved")] review)
            [agent, start]
    unless (F.effectiveType [] == bridge) (die "Missing implicit bridge")
    unless (F.effectiveType [at (F.OnComplete (F.AddLabels [F.Literal "assigned"]))] == bridge)
        (die "A completion hook suppressed the implicit bridge")
    unless (F.effectiveType (F.fields task) == Nothing) (die "Agent became a bridge")
    unless (all ((== Just (F.Literal "merge")) . F.effectiveType)
        [[merge], [agent, merge], [merge, agent]]) (die "Explicit type lost precedence")
    unless (F.target (F.trigger task) == review && start `elem` F.fields task)
        (die "Start hook and board target must remain independent")

testParser :: IO ()
testParser = do
    input <- T.readFile "examples/workflow.flow"
    F.Workflow ds <- either die pure (parseFlow "workflow.flow" input)
    let boards = concat [xs | F.At _ (F.Board _ xs) <- ds]
        schedules = concat [xs | F.At _ (F.Schedule xs) <- ds]
        merges = concat [xs | F.At _ (F.AfterMerge xs) <- ds]
        settings = [k | F.At _ (F.Settings k _) <- ds]
    unless ([length boards, length schedules, length merges, length settings]
            == [13,2,1,10]) (die "Unexpected section or scenario count")
    case [s | F.At _ s <- boards, F.name s == "task_maker"] of
        [s] -> do
            let F.At _ dest = F.target (F.trigger s)
                starts = [v | F.At _ (F.OnStart (F.SetStatus (F.At _ v))) <- F.fields s]
            unless (dest == F.Alias "InReview" && starts == [F.Alias "InProgress"])
                (die "Parsed hook changed the target")
        _ -> die "Expected one task_maker"
    let docExample = "Ready:\r\n    ## Plan\r\n    ## Дальше\r\n    x: !\"a b\" -> Done\r\n        prompt $P"
    case parseFlow "-" docExample of
        Right (F.Workflow [F.At _ (F.Board _ [F.At _ s])]) -> do
            unless ([v | Just (F.At _ v) <- [F.description s]] == ["Plan\nДальше"])
                (die "Description lost")
            unless ([v | F.At _ (F.Prompt v) <- F.fields s] == [F.Reference "P"])
                (die "Reference lost")
        _ -> die "CRLF or EOF parsing failed"
    case parseFlow "-" "git:\n    github_token env(\"UNSET_TEST_TOKEN\")\n" of
        Right (F.Workflow [F.At _ (F.Settings "git" [F.At _ (_, F.Environment "UNSET_TEST_TOKEN")])]) -> pure ()
        _ -> die "Expected an unresolved environment reference"
    let bad = [ "Ready:\n   x: a -> Done"
              , "Ready:\n    ## Detached\n\n    x: a -> Done"
              , "Ready:\n    x: a -> Done\n        agnet foo"
              , "Ready:\n    x: a ->"
              , "schedule:\n    x: every 0h"
              , "after_merge:\n    x: every 1h"
              , "const A = \"bad\\q\""
              , "settings:\n    items [1,]"
              ]
    mapM_ (\s -> unless (isLeft (parseFlow "-" s)) (die ("Accepted " ++ show s))) bad

testValidator :: IO ()
testValidator = do
    let pre = "statuses:\n    ready = \"Ready\"\n    in_progress = \"In progress\"\nReady:\n"
        valid = pre <> "    job: ok -> InProgress\n        on_start status Ready\n        on_start add_labels ok\n        model $M\nconst M = \"model\"\nterminal: Icebox\n"
        check source expected = do
            tree <- either die pure (parseFlow "test" source)
            let messages = map (renderIssue "test" source) (validate tree)
            unless (length messages == length expected && and (zipWith isInfixOf expected messages))
                (die ("Expected " ++ show expected ++ ", got " ++ show messages))
    check valid []
    check (pre <> "    job: ok & !ok -> InProgres\n        prompt $BAD\n")
        ["both required and forbidden", "Did you mean 'InProgress'?", "Unknown constant 'BAD'"]
    check (pre <> "    job: ok -> Ready\n        on_start status Missing\n        on_start status Ready\n")
        ["test:6:25: Unknown status", "Duplicate field 'on_start status'"]
    check (valid <> "schedule:\n    disabled job: every 24h\n")
        ["Duplicate scenario 'job'"]
    check "statuses:\n    in_review = \"A\"\n    in__review = \"B\""
        ["Duplicate status alias"]
    check "const M = \"A\"\nconst M = \"B\"" ["Duplicate constant"]
    check "settings:\n    a 1\nsettings:\n    b 2" ["Duplicate section"]
    check "git:\n    repos:\n        a true\n        a false" ["Duplicate setting"]
    check "defaults:\n    agent master" ["Invalid default"]
    check "after_merge:\n    disabled x:\n        on_complete action $BAD" ["Unknown constant"]
    check "Missing:\n    x: ok -> \"Custom\"" ["Unknown status 'Missing'"]
    check (pre <> "    x: ok -> Ready\n        retry 1\n        retry 0") ["Duplicate field 'retry'"]

testEncoder :: IO ()
testEncoder = do
    let source = "settings:\n    timeout 1h\n    max_concurrent 2\ngit:\n    github_token env(\"TOKEN\")\nstatuses:\n    in_review = \"In review\"\nterminal: InReview, Icebox\ndefaults:\n    retry 2\nInReview:\n    ## Тест\n    z: a & !b -> InReview\n        on_start status InReview\n        on_start add_labels done\n        retry 0\n    a: ok -> InReview\n        agent master\n        prompt $P\nconst P = \"Hi #{issue_number}\"\nschedule:\n    disabled job: every 24h\n        agent bot\nafter_merge:\n    publish:\n        agent bot"
    tree <- either die pure (parseFlow "-" source)
    unless (environmentNames tree == ["TOKEN"] && isLeft (encodeFlow [] tree))
        (die "Expected missing environment variable")
    bytes <- either (die . show) pure (encodeFlow [("TOKEN","synthetic")] tree)
    let expected = unlines
            [ "{\"timeout\":\"1h\",\"max_concurrent\":2,\"git\":{\"github_token\":\"synthetic\"},"
            , "\"statuses\":{\"in_review\":\"In review\"},\"terminal_statuses\":[\"In review\",\"Icebox\"],"
            , "\"scenarios\":{\"z\":{\"description\":\"\\u0422\\u0435\\u0441\\u0442\",\"type\":\"bridge\","
            , "\"trigger_status\":\"In review\",\"next_status\":\"In review\",\"required_labels\":[\"a\"],"
            , "\"without_labels\":[\"b\"],\"retry\":0,\"on_start\":{\"status\":\"In review\",\"add_labels\":[\"done\"]}},"
            , "\"a\":{\"trigger_status\":\"In review\",\"next_status\":\"In review\",\"required_labels\":[\"ok\"],"
            , "\"agent\":\"master\",\"prompt\":\"Hi #{issue_number}\",\"retry\":2},"
            , "\"job\":{\"trigger\":{\"type\":\"schedule\",\"schedule\":{\"every\":\"24h\"}},\"disable\":true,\"agent\":\"bot\",\"retry\":2},"
            , "\"publish\":{\"trigger\":{\"type\":\"after_merge\"},\"agent\":\"bot\",\"retry\":2}}}"
            ]
    value <- either die pure (JSON.eitherDecode (Bytes.pack expected) :: Either String JSON.Value)
    unless (JSON.eitherDecode bytes == Right value) (die "Encoded JSON mismatch")
    unless ("\"scenarios\":{\"z\":" `isInfixOf` Bytes.unpack bytes) (die "Scenario order changed")
    invalid <- either die pure (parseFlow "-" "settings:\n    scenarios 1")
    unless (isLeft (encodeFlow [] invalid)) (die "Reserved root key collision")

testDecoder :: IO ()
testDecoder = do
    let board = "{\"trigger_status\":\"Ready\",\"next_status\":\"Ready\",\"type\":\"bridge\",\"disable\":false}"
        input = "{\"statuses\":{\"ready\":\"Ready\"},\"scenarios\":{\"z\":" <> board <>
            ",\"job\":{\"agent\":\"bot\",\"trigger\":{\"type\":\"after_merge\"}}," <>
            "\"a\":" <> board <> "}}"
    source <- either die pure (decodeFlow input)
    assertEqual "ordered grouping"
        "statuses:\n    ready = \"Ready\"\n\nReady:\n    z: -> Ready\n\n    a: -> Ready\n\nafter_merge:\n    job:\n        agent \"bot\"\n"
        (Text.unpack (Text.stripEnd source <> "\n"))
    let bad = [ "{\"scenarios\":{},\"scenarios\":{}}"
              , "{\"scenarios\":{\"job\":{\"unknown\":true}}}"
              , "{\"scenarios\":{},\"unsupported\":null}"
              , "{"
              ]
    unless (all (isLeft . decodeFlow) bad) (die "Lossy or invalid JSON accepted")
    example <- T.readFile "examples/workflow.flow"
    flow <- either die pure (parseFlow "-" example)
    bytes <- either (die . show) pure (encodeFlow [(k,"fixture") | k <- environmentNames flow] flow)
    decoded <- either die pure (decodeFlow (decodeUtf8 (Bytes.toStrict bytes)))
    roundTree <- either die pure (parseFlow "-" decoded)
    roundBytes <- either (die . show) pure (encodeFlow [] roundTree)
    unless (JSON.eitherDecode bytes == (JSON.eitherDecode roundBytes :: Either String JSON.Value))
        (die "Full fixture round trip changed JSON")

testGraph :: IO ()
testGraph = do
    input <- T.readFile "examples/workflow.flow"
    tree <- either die pure (parseFlow "-" input)
    let run args = do
            (fmt,opt) <- G.options args
            G.graph fmt opt tree
        render = either die pure . run
    plain <- render ["--format","ascii"]
    full <- render ["--format","ascii","--show-disabled","--agents","--labels"]
    unless (length (Text.lines plain) == 11 && length (Text.lines full) == 16)
        (die "Unexpected graph size")
    unless (all (\s -> Text.isInfixOf s full)
        ["every 24h","@falconer","after_merge","!plan/approved","@architect"])
        (die "Missing trigger, label or agent")
    one <- render ["--scenario","developer","--compact"]
    unless (Text.isInfixOf "developer" one && not (Text.isInfixOf "reviewer" one))
        (die "Unexpected scenario filter")
    hidden <- render ["--scenario","discover_features","--format","dot"]
    unless (Text.isInfixOf "style=dashed" hidden && Text.isInfixOf "72h" hidden)
        (die "Missing disabled scenario")
    unless (isLeft (run ["--scenario","missing"]) && isLeft (run ["--format","gif"]))
        (die "Invalid graph option accepted")

testFormat :: IO ()
testFormat = do
    let raw = "\r\n# Notes\r\n\r\n\r\nsettings:\n    url   env(\"UNSET\")\nstatuses:\n    ready=\"Ready\"\nReady:\n    ##Hi  there\n    r:a&!b->Ready  \n        prompt   $P\nconst P=\"a  & b, # c\""
        expected = "# Notes\n\nsettings:\n    url env(\"UNSET\")\nstatuses:\n    ready = \"Ready\"\nReady:\n    ## Hi  there\n    r: a & !b -> Ready\n        prompt $P\nconst P = \"a  & b, # c\"\n"
    unless (formatFlow "-" raw == Right expected) (die ("Unexpected format result " ++ show (formatFlow "-" raw)))
    unless (isLeft (formatFlow "-" "bad")) (die "Formatted invalid input")
    source <- T.readFile "examples/workflow.flow"
    formatted <- either die pure (formatFlow "-" source)
    unless (formatFlow "-" formatted == Right formatted) (die "Unstable formatting")
