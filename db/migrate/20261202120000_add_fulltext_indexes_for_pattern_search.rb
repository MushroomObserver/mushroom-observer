# frozen_string_literal: true

# `Observation.pattern` matched a leading-wildcard LIKE against
# `observations`.`where` concatenated with `names`.`search_name`, which
# no index can serve: a scan of the whole join, 14-38 seconds per page
# view in production.
#
# Adding the first FULLTEXT index to a table rebuilds it, because InnoDB
# adds a hidden FTS_DOC_ID column -- `ALGORITHM=INPLACE` is accepted
# here and is not diagnostic, so the cost was timed instead. Against a
# production dump: 5.3s for `observations` (659,425 rows, 214MB data,
# 137MB index) and 1.1s for `names` (71,547 rows), which the 7.3x
# local-to-production factor in .claude/rules/migration_cost.md puts
# near 40 seconds of deploy window.
class AddFulltextIndexesForPatternSearch < ActiveRecord::Migration[7.2]
  def up
    add_index(:observations, :where, type: :fulltext,
                                     name: :fulltext_observations_where)
    add_index(:names, :search_name, type: :fulltext,
                                    name: :fulltext_names_search_name)
  end

  def down
    remove_index(:observations, name: :fulltext_observations_where)
    remove_index(:names, name: :fulltext_names_search_name)
  end
end
