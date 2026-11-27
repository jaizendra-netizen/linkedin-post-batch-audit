require "csv"

# Checks for a batch of LinkedIn posts, following the steps of the LinkedIn Content Strategy playbook:
# count every post against the length band, keep numbered lists to 40% of a batch, gate every topic on
# active discussion in the last 30 days with a source noted, keep comments to one to three sentences
# ending in a real question, and rank commenters above likers.
module PostAudit
  MAX_NUMBERED_SHARE = 0.40
  TOPIC_WINDOW_DAYS  = 30
  NUMBERED           = "numbered_list"

  class InputError < Exception; end

  record Post, id : String, chars : Int32, structure : String, angle : String, visual : String,
    topic_source : String, topic_days : Int32?

  # Parse "id,chars,structure,angle,visual,topic_source,topic_days". A blank topic_days means unknown.
  def self.parse_posts(text : String) : Array(Post)
    posts = [] of Post
    rows = CSV.parse(text.strip)
    rows.each_with_index do |r, i|
      next if r.empty? || (r.size == 1 && r[0].strip.empty?)
      next if i == 0 && r[0].downcase == "id"
      raise InputError.new("row #{i + 1}: expected 7 columns") unless r.size == 7
      chars = r[1].strip.to_i? || raise InputError.new("row #{i + 1}: chars must be a whole number")
      raise InputError.new("row #{i + 1}: chars must be more than 0") if chars <= 0
      days = nil
      unless r[6].strip.empty?
        d = r[6].strip.to_i? || raise InputError.new("row #{i + 1}: topic_days must be a whole number or blank")
        raise InputError.new("row #{i + 1}: topic_days must be at least 0") if d < 0
        days = d
      end
      posts << Post.new(r[0].strip, chars, r[2].strip.downcase, r[3].strip.downcase, r[4].strip.downcase, r[5].strip, days)
    end
    posts
  end

  enum Band
    Below
    Inside
    Above
  end

  def self.band(chars : Int32, min : Int32, max : Int32) : Band
    raise InputError.new("min must be less than or equal to max") if min > max
    return Band::Below if chars < min
    return Band::Above if chars > max
    Band::Inside
  end

  # Share of the batch that is a numbered list, as a fraction.
  def self.numbered_share(posts : Array(Post)) : Float64
    return 0.0 if posts.empty?
    posts.count { |p| p.structure == NUMBERED }.to_f / posts.size
  end

  # A batch passes when numbered lists are no more than 40% of it.
  def self.numbered_ok?(posts : Array(Post)) : Bool
    # compare on whole numbers to avoid float edge cases at exactly 40%
    posts.count { |p| p.structure == NUMBERED } * 5 <= posts.size * 2
  end

  # A topic passes the gate when it has a source noted and was in active discussion within the last 30 days.
  def self.topic_gate(p : Post) : String?
    return "no source noted" if p.topic_source.empty?
    d = p.topic_days
    return "discussion age unknown" if d.nil?
    return "last discussed #{d} days ago (limit #{TOPIC_WINDOW_DAYS})" if d > TOPIC_WINDOW_DAYS
    nil
  end

  # Counts per value for one dimension (structure, angle or visual), most frequent first.
  def self.variety(posts : Array(Post), dim : Symbol) : Array({String, Int32})
    counts = Hash(String, Int32).new(0)
    posts.each do |p|
      key = case dim
            when :structure then p.structure
            when :angle     then p.angle
            else                 p.visual
            end
      counts[key] += 1
    end
    counts.to_a.sort_by { |k, v| {-v, k} }
  end

  # Number of sentences: runs of text ending in . ! or ? (a trailing fragment counts as one).
  def self.sentence_count(text : String) : Int32
    t = text.strip
    return 0 if t.empty?
    parts = t.split(/(?<=[.!?])\s+/).reject(&.strip.empty?)
    parts.size
  end

  # A comment fits when it is one to three sentences and ends with a question.
  def self.comment_problems(text : String) : Array(String)
    problems = [] of String
    n = sentence_count(text)
    problems << "empty comment" if n == 0
    problems << "#{n} sentences (keep to one to three)" if n > 3
    problems << "does not end with a question" if n > 0 && !text.strip.ends_with?("?")
    problems
  end

  record Responder, name : String, kind : String

  # Parse "name,type" with type commenter or liker.
  def self.parse_responders(text : String) : Array(Responder)
    out = [] of Responder
    CSV.parse(text.strip).each_with_index do |r, i|
      next if r.empty? || (r.size == 1 && r[0].strip.empty?)
      next if i == 0 && r[0].downcase == "name"
      raise InputError.new("row #{i + 1}: expected name,type") unless r.size == 2
      kind = r[1].strip.downcase
      raise InputError.new("row #{i + 1}: type must be commenter or liker") unless kind == "commenter" || kind == "liker"
      out << Responder.new(r[0].strip, kind)
    end
    out
  end

  # Commenters rank above likers; each group keeps its input order.
  def self.rank_responders(list : Array(Responder)) : Array(Responder)
    list.select { |r| r.kind == "commenter" } + list.select { |r| r.kind == "liker" }
  end
end
