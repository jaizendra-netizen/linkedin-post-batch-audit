require "./audit"

def usage
  STDERR.puts "usage:\n  post-audit batch posts.csv --min N --max N\n  post-audit comment \"text\"\n  post-audit responders responders.csv"
  exit 2
end

def fail(msg : String)
  STDERR.puts "error: #{msg}"
  exit 2
end

def int_opt(args : Array(String), name : String) : Int32
  i = args.index(name) || usage
  v = args[i + 1]?.try(&.to_i?) || fail("#{name} needs a whole number")
  fail("#{name} must be more than 0") if v <= 0
  v
end

cmd = ARGV[0]? || usage
begin
  case cmd
  when "batch"
    path = ARGV[1]? || usage
    min = int_opt(ARGV, "--min")
    max = int_opt(ARGV, "--max")
    text = File.exists?(path) ? File.read(path) : fail("cannot read #{path}")
    posts = PostAudit.parse_posts(text)
    failed = false
    puts "length band #{min}-#{max} characters"
    posts.each do |p|
      b = PostAudit.band(p.chars, min, max)
      line = "#{p.id}: #{p.chars} chars (#{b.to_s.downcase})"
      gate = PostAudit.topic_gate(p)
      line += "; topic gate: #{gate}" if gate
      failed = true if b != PostAudit::Band::Inside || gate
      puts line
    end
    share = (PostAudit.numbered_share(posts) * 100).round(1)
    ok = PostAudit.numbered_ok?(posts)
    failed = true unless ok
    puts "numbered lists: #{share}% of the batch (#{ok ? "within" : "over"} the 40% limit)"
    {structure: :structure, angle: :angle, visual: :visual}.each do |label, dim|
      puts "#{label}: " + PostAudit.variety(posts, dim).map { |k, v| "#{k} x#{v}" }.join(", ")
    end
    exit(failed ? 1 : 0)
  when "comment"
    text = ARGV[1]? || usage
    problems = PostAudit.comment_problems(text)
    if problems.empty?
      puts "comment fits: #{PostAudit.sentence_count(text)} sentence(s), ends with a question"
    else
      problems.each { |pr| puts "problem: #{pr}" }
      exit 1
    end
  when "responders"
    path = ARGV[1]? || usage
    text = File.exists?(path) ? File.read(path) : fail("cannot read #{path}")
    PostAudit.rank_responders(PostAudit.parse_responders(text)).each_with_index do |r, i|
      puts "#{i + 1}. #{r.name} (#{r.kind})"
    end
  else
    usage
  end
rescue e : PostAudit::InputError
  fail e.message.to_s
end
