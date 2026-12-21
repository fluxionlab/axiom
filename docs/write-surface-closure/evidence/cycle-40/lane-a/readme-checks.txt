# README.mbt.md at d9076f6: forms that must not appear (acceptance record lane A next step, item 1)
git grep -c -F '@test_support' d9076f6 -- README.mbt.md: 0
git grep -c -F 'TestCap' d9076f6 -- README.mbt.md: 0
git grep -c -F '@kernel.Cap' d9076f6 -- README.mbt.md: 0
git grep -c -F 'test_writer' d9076f6 -- README.mbt.md: 0
git grep -c -F 'TestWriter' d9076f6 -- README.mbt.md: 0
# direct-write calls left in README code blocks (ctrl./rt./ctrl_v1. ... .create_fact etc. other than wctx.)
[grep done]
