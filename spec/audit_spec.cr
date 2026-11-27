require "spec"
require "../src/audit"

include PostAudit

SAMPLE = File.read(File.join(__DIR__, "../examples/posts.csv"))

describe PostAudit do
  describe ".parse_posts" do
    it "parses a batch" do
      posts = PostAudit.parse_posts(SAMPLE)
      posts.size.should eq 5
      posts[0].chars.should eq 1320
      posts[3].topic_days.should be_nil
      posts[1].structure.should eq "numbered_list"
    end

    it "rejects a short row" do
      expect_raises(InputError, /7 columns/) { PostAudit.parse_posts("a,1,2") }
    end

    it "rejects non-numeric chars" do
      expect_raises(InputError, /whole number/) { PostAudit.parse_posts("a,x,s,a,v,src,3") }
    end

    it "rejects zero chars and negative days" do
      expect_raises(InputError, /more than 0/) { PostAudit.parse_posts("a,0,s,a,v,src,3") }
      expect_raises(InputError, /at least 0/) { PostAudit.parse_posts("a,10,s,a,v,src,-1") }
    end
  end

  describe ".band" do
    it "places a post against the band" do
      PostAudit.band(1000, 1200, 1500).should eq Band::Below
      PostAudit.band(1200, 1200, 1500).should eq Band::Inside
      PostAudit.band(1500, 1200, 1500).should eq Band::Inside
      PostAudit.band(1501, 1200, 1500).should eq Band::Above
    end

    it "rejects an inverted band" do
      expect_raises(InputError) { PostAudit.band(10, 20, 10) }
    end
  end

  describe "numbered lists" do
    it "measures the share" do
      PostAudit.numbered_share(PostAudit.parse_posts(SAMPLE)).should eq 0.4
      PostAudit.numbered_share([] of Post).should eq 0.0
    end

    it "allows exactly 40% and rejects more" do
      PostAudit.numbered_ok?(PostAudit.parse_posts(SAMPLE)).should be_true
      more = PostAudit.parse_posts(SAMPLE + "\npost-6,1300,numbered_list,x,y,src,1")
      PostAudit.numbered_ok?(more).should be_false
    end
  end

  describe ".topic_gate" do
    it "passes a sourced, recent topic" do
      PostAudit.topic_gate(PostAudit.parse_posts(SAMPLE)[0]).should be_nil
    end

    it "fails a missing source, an unknown age and an old topic" do
      posts = PostAudit.parse_posts(SAMPLE)
      PostAudit.topic_gate(posts[3]).should eq "no source noted"
      PostAudit.topic_gate(posts[4]).should eq "last discussed 41 days ago (limit 30)"
      p = PostAudit.parse_posts("a,10,s,a,v,src,")[0]
      PostAudit.topic_gate(p).should eq "discussion age unknown"
    end

    it "accepts exactly 30 days" do
      PostAudit.topic_gate(PostAudit.parse_posts("a,10,s,a,v,src,30")[0]).should be_nil
    end
  end

  describe ".variety" do
    it "counts values, most frequent first" do
      v = PostAudit.variety(PostAudit.parse_posts(SAMPLE), :structure)
      v.first.should eq({"numbered_list", 2})
      PostAudit.variety(PostAudit.parse_posts(SAMPLE), :visual).size.should eq 3
    end
  end

  describe "comments" do
    it "counts sentences" do
      PostAudit.sentence_count("One. Two! Three?").should eq 3
      PostAudit.sentence_count("   ").should eq 0
      PostAudit.sentence_count("No punctuation").should eq 1
    end

    it "accepts one to three sentences ending in a question" do
      PostAudit.comment_problems("That second point matches what I saw. How did you pick the sample?").should be_empty
    end

    it "flags long comments and missing questions" do
      PostAudit.comment_problems("A. B. C. D?").should eq ["4 sentences (keep to one to three)"]
      PostAudit.comment_problems("Nice post.").should eq ["does not end with a question"]
      PostAudit.comment_problems("").should eq ["empty comment"]
    end
  end

  describe "responders" do
    it "ranks commenters above likers and keeps input order inside each group" do
      list = PostAudit.parse_responders(File.read(File.join(__DIR__, "../examples/responders.csv")))
      ranked = PostAudit.rank_responders(list)
      ranked.map(&.name).should eq ["Person B (made-up)", "Person D (made-up)", "Person A (made-up)", "Person C (made-up)"]
    end

    it "rejects an unknown type" do
      expect_raises(InputError, /commenter or liker/) { PostAudit.parse_responders("x,follower") }
    end
  end
end
