# frozen_string_literal: true

# Layout CSS-class slot setters + defaulters, mixed into
# `Views::FullPageBase`.
#
# Action views call the setters from their `view_template`
# (`container_class(:wide)`, `column_classes(:nine_three)`, etc.) to
# populate `content_for(:container_class)` / `(:left_columns)` /
# `(:right_columns)` / `(:content_padding)`. `Views::FullPageBase#
# around_template` runs the matching `default_*` defaulters AFTER
# the action's `view_template` has finished, applying default values
# to any slot the action didn't set. By the time
# `Views::Layouts::Application` renders, every slot is guaranteed
# to be populated — the layout just reads, no defaulter logic on its
# side.
module Views::FullPageBase::LayoutClasses
  # Left/right column-class pairs, keyed by profile name. `:twelve`
  # (untouched, no-split) is also the fallback for any unrecognized
  # name, matching the old case statement's `else` branch.
  #
  # `:opposed_columns` holds the right column to a fixed width
  # (sm: 6, md: 4, lg: 3) and gives the left column the remainder,
  # so the right side keeps its width and the left absorbs the rest.
  # `lg`, not `xl` -- this branch has no `xl` breakpoint wired up
  # (see _utilities_bs4.scss's display-utilities comment); `lg` is
  # the ceiling tier here.
  COLUMN_PAIRS = {
    nine_three: lambda {
      [Components::Column.classes_for(xs: 12, md: 9, lg: 8),
       Components::Column.classes_for(xs: 12, md: 3, lg: 4)]
    },
    eight_four: lambda {
      [Components::Column.classes_for(xs: 12, md: 8, lg: 7),
       Components::Column.classes_for(xs: 12, md: 4, lg: 5)]
    },
    four_eight: lambda {
      [Components::Column.classes_for(xs: 12, md: 5, lg: 4),
       Components::Column.classes_for(xs: 12, md: 7, lg: 8)]
    },
    seven_five: lambda {
      [Components::Column.classes_for(xs: 12, md: 7),
       Components::Column.classes_for(xs: 12, md: 5)]
    },
    six: lambda {
      [Components::Column.classes_for(xs: 12, md: 6, lg: 8),
       Components::Column.classes_for(xs: 12, md: 6, lg: 4)]
    },
    six_even: lambda {
      [Components::Column.classes_for(xs: 12, md: 6),
       Components::Column.classes_for(xs: 12, md: 6)]
    },
    opposed_columns: lambda {
      [Components::Column.classes_for(xs: 12, sm: 6, md: 8, lg: 9),
       Components::Column.classes_for(xs: 12, sm: 6, md: 4, lg: 3)]
    },
    twelve: lambda {
      full = Components::Column.classes_for(xs: 12)
      [full, full]
    }
  }.freeze

  # ----- Width of the layout's main content container --------------

  def container_class(container = :text)
    container ||= :text
    content_for(:container_class, flush: true) do
      Components::Container.class_for(container)
    end
  end

  def default_container_class
    return if content_for?(:container_class)

    container_class
  end

  # ----- Left + right column classes (sync title bar with body) ----

  def column_classes(columns = :twelve)
    content_for(:left_columns, flush: true) do
      left_column_class_for(columns)
    end
    content_for(:right_columns, flush: true) do
      right_column_class_for(columns)
    end
    # Lets Header::PageTitle tell a two-column split from the :twelve
    # (untouched, full-width) default -- right-column content (interest
    # icons, the prev/next pager) only has a column to render into
    # when this is set.
    content_for(:has_columns, flush: true) { columns == :twelve ? "" : "1" }
  end

  def default_column_classes
    return if content_for?(:left_columns)

    column_classes
  end

  # Same left/right ratio `column_classes` uses, for a body-only grid
  # split that shouldn't also narrow the title bar (`column_classes`
  # sets `has_columns`, which does that).
  def left_column_class_for(columns)
    class_names(column_pair_for(columns)[0])
  end

  def right_column_class_for(columns)
    class_names(column_pair_for(columns)[1])
  end

  # ----- Horizontal padding inside the main container ---------------

  def content_padding(content_has = nil)
    content_has ||= default_content_has
    # `content_for?` treats a blank captured value as unset, so the
    # :panels branch (an intentionally empty class string) can't rely
    # on it to tell `default_content_padding` this slot was already
    # explicitly set -- track that separately.
    @content_padding_set = true
    content_for(:content_padding, flush: true) do
      content_has == :no_panels ? "px-card" : ""
    end
  end

  def default_content_padding
    return if @content_padding_set

    content_padding
  end

  private

  # `index`/`show` actions default to `:panels` since their content
  # is conventionally wrapped in cards/panels already. Every
  # `*::Search::New` view is also always `Components::Form::Search`,
  # entirely panel-wrapped, despite the `new` action name --
  # recognized here so none of those views needs an explicit
  # `content_padding(:panels)` call.
  def default_content_has
    return :panels if action_name.in?(%w[index show])
    return :panels if self.class.name&.end_with?("::Search::New")

    :no_panels
  end

  def column_pair_for(columns)
    (COLUMN_PAIRS[columns] || COLUMN_PAIRS[:twelve]).call
  end
end
