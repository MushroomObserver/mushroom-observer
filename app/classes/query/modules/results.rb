# frozen_string_literal: true

##############################################################################
#
#  :module: Results
#
#  Caching note:
#  Query caches results, and result_ids.  Any of results, result_ids,
#  num_results, or paginate populates result_ids, however result records are
#  only instantiated as necessary. (Jason found that requesting all the ids was
#  not significantly slower than requesting the count, while calling _both_ was
#  nearly twice as long as just one.  So, there was no reason to optimize the
#  query if you only want the number of results.)
#
#  NOTE: Calling most of these will `initialize_query`,
#        i.e., instantiate the requested page of query results.
#
#  == Instance Methods:
#
#  num_results::        Number of results the query returns.
#  results::            Array of all results, instantiated.
#  result_ids::         Array of all results, just ids.
#  index::              Index of a given id or object in the results.
#  paginate::           Array of subset of results, instantiated.
#  paginate_ids::       Array of subset of results, just ids.
#  clear_cache::        Clear results cache.
#
#  Add additional arguments to the three "global" Arrays immediately below:
#
#  RESULTS_ARGS::       Args passed to +select_values+ via +result_ids+.
#  INSTANTIATE_ARGS::   Args passed to +model.all+ via +instantiate_results+.
#
##############################################################################

module Query::Modules::Results
  attr_reader :need_letters

  # Args accepted by +results+, +result_ids+, +num_results+.  (These are passed
  # through into +select_values+.)
  RESULTS_ARGS = [:limit].freeze

  # Long enough to cover paging through one set of search results, short
  # enough that a new record turns up in a repeat of that search.
  RESULT_IDS_TTL = 5.minutes

  # Args accepted by +instantiate_results+ (and +paginate+ and +results+ since
  # theycall +instantiate_results+, too).
  INSTANTIATE_ARGS = [:include].freeze

  # Number of results the query returns.
  def num_results(_args = {})
    initialize_query unless initialized?
    @num_results ||= result_ids&.size || 0
  end

  # Array of all results, just ids, or the first `limit:` of them.
  def result_ids(args = {})
    initialize_query unless initialized?
    expect_args(:result_ids, args, RESULTS_ARGS)
    return limited_result_ids(args[:limit]) if args[:limit]

    @result_ids ||= cached_result_ids
  end

  # Asks the database for only that many rows, unless every id is already
  # in hand or letter pagination needs them all to order by.
  def limited_result_ids(limit)
    return result_ids.first(limit) if @result_ids || need_letters

    @scopes.limit(limit).ids
  end

  # Returns an array of ids for each letter that has a record present.
  def ids_by_letter
    @letters = {}
    ids = []
    minimal_letter_query_of_all_results.each do |id, title|
      letter = title[0, 1]
      @letters[id] = letter.upcase if /[a-zA-Z]/.match?(letter)
      ids << id
    end
    ids
  end

  # Tries to be light about it, by selecting only two values, `id` and `title`.
  # NOTE: `select(:id, :title)` would return AR instances having only those
  # attributes - lighter, but still objects, and too heavy. We have to call
  # `connection.select_rows` to return simple arrays. `alphabetical_by`
  # returns an AR `Model[:column]`. We check the first four chars of
  # that column.
  def minimal_letter_query_of_all_results
    model.connection.select_rows(
      @scopes.select(model[:id], alphabetical_by[0..3].as("title")).distinct
    )
  end

  # The column `model.order_by(:name)` sorts by, as a bare Arel
  # attribute -- no Query subclass needs to declare this separately.
  # Nil when that column isn't a plain attribute (Image's "sort by
  # name" groups by a `MIN(...)` aggregate instead); callers treat
  # nil as "no letter pager available."
  def alphabetical_by
    node = model.order_by(:name, viewer: viewer).order_values.first
    node = node.expr if node.respond_to?(:expr)
    node if node.is_a?(Arel::Attributes::Attribute)
  end

  # Array of all results, instantiated.
  def results(args = {})
    initialize_query unless initialized?
    instantiate_args, results_args = split_args(args, INSTANTIATE_ARGS)
    instantiate_results(result_ids(results_args), instantiate_args)
  end

  # Let caller supply results if they happen to have them.  *NOTE*: These had
  # better all be valid instances of +model+ -- no error checking is done!!
  def results=(list)
    @result_ids = list.map(&:id)
    @num_results = list.size
    @results = list.each_with_object({}) do |obj, map|
      map[obj.id] ||= obj
    end
  end

  # Let caller supply results if they happen to have them.  *NOTE*: These had
  # better all be valid Integer ids -- no error checking is done!!
  def result_ids=(list)
    @result_ids = list
    @num_results = list.size
  end

  # Get index of a given record / id in the results.
  def index(arg, args = {})
    if arg.is_a?(ActiveRecord::Base)
      result_ids(args).index(arg.id)
    else
      result_ids(args).index(arg.to_s.to_i)
    end
  end

  # Positions `pagination_data` at the page containing `id`'s index in the
  # results -- used when returning to an index from a show page (e.g.
  # clicking "back" after viewing a record) so the index opens on the page
  # that includes that record, instead of page 1.
  def position_pagination_at(id, pagination_data)
    pagination_data.index_at(index(id))
  end

  # need_letters is the table and column name we're indexing
  # change - to just t/f, and store the title column on the query class!
  #
  # Make sure we requery if we change the letter field.
  def need_letters=(letters)
    unless [true, false, 1, 0].include?(letters)
      raise("You must pass a Boolean to 'need_letters'.")
    end

    return if need_letters == letters

    @result_ids = nil
    @num_results = nil
    @need_letters = letters
  end

  # Returns a subset of the results (as ids).
  def paginate_ids(pagination_data)
    initialize_query unless initialized?
    ids = result_ids
    ids, pagination_data = ids_for_letter(ids, pagination_data) if need_letters
    pagination_data.num_total = ids.size
    ids[pagination_data.from..pagination_data.to] || []
  end

  def ids_for_letter(ids, pagination_data)
    pagination_data.used_letters = @letters.values.uniq
    if (letter = pagination_data.letter)
      ids = ids.select { |id| @letters[id] == letter }
    end
    [ids, pagination_data]
  end

  # Returns a subset of the results (as ActiveRecord instances).
  # (Takes args for +instantiate+.)
  def paginate(pagination_data, args = {})
    initialize_query unless initialized?
    instantiate_results(paginate_ids(pagination_data), args)
  end

  # Instantiate a set of records given as an Array of ids.  Returns a list of
  # ActiveRecord instances in the same order as given.  Optional arguments:
  # +include+:: Tables to eager load (see argument of same name in
  #             ActiveRecord::Base#find for syntax).
  def instantiate_results(ids, args = {})
    expect_args(:instantiate, args, INSTANTIATE_ARGS)
    @results ||= {}
    ids.map!(&:to_i)
    needed = (ids - @results.keys).uniq
    add_needed_to_results(needed: needed, args: args) if needed.any?
    ids.filter_map { |id| @results[id] }
  end

  # Clear out the results cache.  Useful if you need to reload results with
  # more eager loading, or if you need to repaginate something with letters.
  def clear_cache
    @results      = nil
    @result_ids   = nil
    @num_results  = nil
    @letters      = nil
  end

  # Raise an error if caller passed any unexpected arguments.
  def expect_args(method, args, expect) # :nodoc:
    extra_args = args.keys - expect
    return if extra_args.empty?

    raise("Unexpected arguments to Query##{method}: #{extra_args.inspect}")
  end

  # Split up a Hash of arguments, putting all the ones in the given list in
  # the first of two Hash's, and all the rest in the other.  Returns two Hash's.
  def split_args(args, keys_in_first) # :nodoc:
    args1 = {}
    args2 = {}
    args.each do |key, val|
      if keys_in_first.include?(key)
        args1[key] = val
      else
        args2[key] = val
      end
    end
    [args1, args2]
  end

  ##############################################################################

  private

  # A pattern search scans a whole table, and the same search arrives
  # again on every page of its results and on every repeat of an
  # impatient reload. Only pattern searches are cached: a few minutes
  # of staleness is tolerable while paging through search results, and
  # is not on an index someone reloads to see what they just posted.
  def cached_result_ids
    key = result_ids_cache_key
    return compute_result_ids unless key

    Rails.cache.fetch(key, expires_in: RESULT_IDS_TTL) { compute_result_ids }
  end

  # `ids_by_letter` fills `@letters` as a side effect that
  # `ids_for_letter` then reads, so a letter-paginated query is left to
  # recompute.
  def result_ids_cache_key
    return nil if need_letters || attributes["pattern"].blank?

    "query_result_ids/#{Digest::SHA256.hexdigest(serialize)}"
  end

  def compute_result_ids
    need_letters ? ids_by_letter : @scopes.ids
  end

  def add_needed_to_results(needed:, args:)
    includes = args[:include] || []
    model.
      # NOTE: limited_id_set truncates ids to MO.query_max_array if too large.
      # This could result in some results not being returned. (See
      # the reject(&:nil?) clause below.)
      where(id: limited_id_set(needed)).
      includes(includes).
      to_a.each { |obj| @results[obj.id] = obj }
  end
end
