#!/usr/bin/env ruby

require 'digest'
require 'fileutils'
require 'nokogiri'
require 'set'
require 'json'
require 'yaml'


class Parser
    def initialize()
        @questions = {}
        @headings = {}
        @parents = {}
        @children = {}
        @questions_for_hid = {}
        @hid_for_question = {}
        @meta = []
        @children[''] = ['2024']
        @children['2024'] = ['2024/TN', '2024/TE', '2024/TA', '2024/TE_only', '2024/TA_only']
        @parents['2024'] = ''
        @parents['2024/TN'] = '2024'
        @parents['2024/TE'] = '2024'
        @parents['2024/TA'] = '2024'
        @parents['2024/TE_only'] = '2024'
        @parents['2024/TE_only'] = '2024'
        @headings['2024'] = 'Gesamter Fragenkatalog'
        @headings['2024/TN'] = 'Technische Kenntnisse der Klasse N'
        @headings['2024/TE'] = 'Technische Kenntnisse der Klassen E und N'
        @headings['2024/TA'] = 'Technische Kenntnisse der Klassen A, E und N'
        @headings['2024/TE_only'] = 'Nur Technik Klasse E (ohne N)'
        @headings['2024/TA_only'] = 'Nur Technik Klasse A (ohne N und E)'
        @questions_for_hid['2024'] = Set.new()
        @questions_for_hid['2024/TN'] = Set.new()
        @questions_for_hid['2024/TE'] = Set.new()
        @questions_for_hid['2024/TA'] = Set.new()
        @questions_for_hid['2024/TE_only'] = Set.new()
        @questions_for_hid['2024/TA_only'] = Set.new()
        @faulty_keys = Set.new()
    end

    attr_reader :faulty_keys


    def parse_darc()
        # system("wget -O darc.html \"https://www.darc.de/der-club/referate/ajw/darc-online-lehrgang/\"")
        File.open('darc.html') do |f|
            doc = Nokogiri::HTML(f)
            doc.css('a').each do |a|
                href = a.attr('href')
                next unless href.index('https://www.darc.de/der-club/referate/ajw/lehrgang') == 0
                short = href.sub('https://www.darc.de/der-club/referate/ajw/', '')
                cat = short.split('/').first
                suffix = ''
                if cat == 'lehrgang-bv'
                elsif cat == 'lehrgang-te'
                    suffix = 'E'
                elsif cat == 'lehrgang-ta'
                    suffix = 'A'
                else
                    raise "oops: got #{short}"
                end
                qid = short.split('#').last
                qid += suffix
                if @questions.include?(qid)
                    # STDERR.puts "Adding hint to #{qid}: #{href}"
                    @questions[qid][:hint] = href
                else
                    STDERR.puts "Unknown qid: #{qid}"
                end
            end
        end
    end

    MATH_RE = /(\$[^$]*\$|\\\[.*?\\\])/m

    # Fragetext für die App: Fließtext mit $...$-Formeln (flutter_math_fork),
    # <u>...</u> und Zeilenumbrüchen. Anführungszeichen "..." werden zu „...“
    # (wie csquotes im früheren LaTeX-Satz). Keine weichen Trennstriche:
    # Flutter bricht dort um, zeichnet aber keinen Strich.
    def question_text(s)
        s = s.dup
        s.gsub!('\\mOhm', 'mΩ')
        s.gsub!('\\milliOhm', 'mΩ')
        s.gsub!('\\kiloOhm', 'kΩ')
        s.gsub!('\\glqq', '"')
        s.gsub!('\\^i', 'î')
        s.gsub!("$\u03bc$", 'μ')
        # Leerzeichen am Rand einer Formel gehören davor bzw. dahinter
        # (z. B. "Dämpfungsfaktor$ D$", "$11,5 $dBd")
        s.gsub!(/\$([^$]*)\$/) do
            inner = $1
            "#{inner[/\A */]}$#{inner.strip}$#{inner[/ *\z/]}"
        end
        opening = true
        parts = s.split(MATH_RE).map do |part|
            if part.start_with?('$') || part.start_with?('\\[')
                math_text(part)
            else
                part = part.gsub('"') do
                    q = opening ? '„' : '“'
                    opening = !opening
                    q
                end
                part = part.gsub(' - ', ' – ').gsub(/ {2,}/, ' ')
                part
            end
        end
        raise "Anführungszeichen nicht paarig: #{s}" unless opening
        parts.join.strip
    end

    def math_text(m)
        m = m.gsub(/(\d),(\d)/, '\\1{,}\\2')
        m = m.gsub('μ', '\\mu ')
        m = m.gsub(/(\d) ?Ohm/, '\\1\\,\\text{Ohm}')
        # Brüche im Fließtext in voller Größe, sonst auf dem Handy kaum lesbar
        m = m.gsub('\\frac{', '\\dfrac{') if m.start_with?('$')
        # "I = ...;  U = ...": zwei Formeln, sichtbar getrennt
        m = m.gsub(/; +/, ';\\quad ')
        m
    end

    def recurse_json(sections, level = 0, prefix = [])
        spacer = '  ' * level
        sections.each.with_index do |section, index|
            id = "#{index}"
            hid = "#{(prefix + [id]).join('/')}"
            parent_hid = prefix.empty? ? '' : "#{prefix.join('/')}"
            title = section['title']
            title.sub!('Prüfungsfragen im Prüfungsteil: ', '')
            # STDERR.puts "#{spacer}[#{parent_hid}] => [#{hid}] #{title}"
            @headings[hid] = title
            @children[parent_hid] ||= []
            @children[parent_hid] << hid
            @parents[hid] = parent_hid
            if section['sections']
                recurse_json(section['sections'], level + 1, prefix + [id])
            end
            if section['questions']
                section['questions'].each do |question|

                    qid = '2024_' + question['number']
                    qid = "#{qid}#{@id_suffix}"

                    # next unless qid == '2024_VC102'
                    data = {}
                    # STDERR.puts "-" * 30 + qid + "-" * 30
                    data[:question] = question_text(question['question'])
                    if question['picture_question']
                        path = Dir["../bnetza-2024/svgs/#{question['picture_question']}*"].sort.first
                        if path.include?('.svg')
                            svg_dom = Nokogiri::XML(File.read(path)).css('svg')
                            data[:challenge_svg] = File.basename(path)
                            data[:challenge_svg_width] = svg_dom.attr('width').to_s.to_f
                            data[:challenge_svg_height] = svg_dom.attr('height').to_s.to_f
                        else
                            data[:challenge_png] = File.basename(path)
                        end
                    end
                    if (question['answer_a'] || '').empty? && (question['answer_b'] || '').empty? &&
                       (question['answer_c'] || '').empty? && (question['answer_d'] || '').empty?
                        data[:answers_svg] = []
                        data[:answers_svg_width] = []
                        data[:answers_svg_height] = []
                        ['a', 'b', 'c', 'd'].each do |letter|
                            path = '../bnetza-2024/svgs/' + question['picture_' + letter] + '.svg'
                            data[:answers_svg] << File.basename(path)
                            svg_dom = Nokogiri::XML(File.read(path)).css('svg')
                            data[:answers_svg_width] << svg_dom.attr('width').to_s.to_f
                            data[:answers_svg_height] << svg_dom.attr('height').to_s.to_f
                        end
                    else
                        data[:answers] = %w(a b c d).map { |letter| question_text(question['answer_' + letter]) }
                    end
                    raise 'nope' if @questions.include?(qid)
                    @questions[qid] = data

                    if prefix.first == '2024' && prefix[1] == '0'
                        classes = ['N', 'E', 'A'][question['class'].to_i - 1, 3]
                        classes << 'E_only' if question['class'] == '2'
                        classes << 'A_only' if question['class'] == '3'
                        classes.each do |c|

                            insert_id = "T#{c}"
                            sub_prefix = prefix + [id]
                            sub_prefix[1] = insert_id
                            lhid = sub_prefix.join('/')
                            lparent_hid = sub_prefix[0, sub_prefix.size - 1].join('/')

                            lhid_parts = lhid.split('/')
                            (3..lhid_parts.size).each do |j|
                                sub_parts = lhid_parts[0, j]
                                sub_hid = sub_parts.join('/')
                                sub_parent = sub_parts[0, sub_parts.size - 1].join('/')
                                @children[sub_parent] ||= []
                                @children[sub_parent] << sub_hid unless @children[sub_parent].include?(sub_hid)
                                @parents[sub_hid] = sub_parent
                                patched_sub_hid = sub_hid.split('/')
                                patched_sub_hid[1] = '0'
                                @headings[sub_hid] = @headings[patched_sub_hid.join('/')]
                            end

                            @headings[lhid] = title
                            @children[lparent_hid] ||= []
                            @children[lparent_hid] << lhid unless @children[lparent_hid].include?(lhid)
                            @parents[lhid] = lparent_hid
                            (0..(prefix + [id]).size).each do |l|
                                sub_prefix = (prefix + [id])[0, l]
                                sub_prefix[1] = insert_id
                                lhid = sub_prefix.join('/')
                                lparent_hid = sub_prefix[0, sub_prefix.size - 1].join('/')
                                @questions_for_hid[lhid] ||= Set.new()
                                @questions_for_hid[lhid] << qid
                                unless lhid.include?('_only')
                                    @hid_for_question[qid] ||= lhid
                                    @hid_for_question[qid] = lhid if lhid.size > @hid_for_question[qid].size
                                end

                            end
                        end
                    else
                        (0..(prefix + [id]).size).each do |l|
                            sub_prefix = (prefix + [id])[0, l]
                            lhid = sub_prefix.join('/')
                            @questions_for_hid[lhid] ||= Set.new()
                            @questions_for_hid[lhid] << qid
                            unless lhid.include?('_only')
                                @hid_for_question[qid] ||= lhid
                                @hid_for_question[qid] = lhid if lhid.size > @hid_for_question[qid].size
                            end
                        end
                    end
                end
            end
        end
    end

    def parse_2024
        data = JSON.parse(File.read('../bnetza-2024/fragenkatalog3b.json'))
        recurse_json(data['sections'], 0, ['2024'])
    end

    def finalize
        @exam_questions = {}
        @exam_questions['N'] = []
        @exam_questions['E'] = []
        @exam_questions['A'] = []
        @exam_questions['B'] = []
        @exam_questions['V'] = []
        hid_dict = {
            'N' => '2024/TN',
            'E' => '2024/TE_only',
            'A' => '2024/TA_only',
            'B' => '2024/1',
            'V' => '2024/2',
        }
        hid_dict.each_pair do |key, value|
            q = @questions_for_hid[value].to_a.sort
            (0...25).each do |i|
                i0 = (i * q.size / 25).round
                i1 = ((i + 1) * q.size / 25).round - 1
                @exam_questions[key] << q[i0..i1]
            end
        end


        @questions_for_hid['2024'] |= @questions_for_hid['2024/TN'] | @questions_for_hid['2024/TE'] | @questions_for_hid['2024/TA']
        @questions_for_hid[''] |= @questions_for_hid['2024']
        @questions_for_hid.each_pair do |k, entries|
            @questions_for_hid[k] = entries.to_a.sort
        end
        @headings.reject! { |k, v| k[0, 6] == '2024/0' }
        @children.reject! { |k, v| k[0, 6] == '2024/0' }
        @questions_for_hid.reject! { |k, v| k[0, 6] == '2024/0' }
        @parents.reject! { |x, y| x[0, 6] == '2024/0' }
        @children['2024'].delete('2024/0')
    end

    def dump
        {
            :meta => @meta,
            :questions => @questions,
            :headings => @headings,
            :children => @children,
            :parents => @parents,
            :questions_for_hid => @questions_for_hid,
            :hid_for_question => @hid_for_question,
            :exam_questions => @exam_questions,
        }
    end
end

FileUtils::mkpath('../data')

parser = Parser.new()
# parser.parse_darc()
parser.parse_2024()

STDERR.puts "Errors are here:"
STDERR.puts parser.faulty_keys.to_a.sort.to_yaml

parser.finalize

File.open('../data/questions.json', 'w') do |f|
    f.puts parser.dump.to_json
end

File.open('../data/questions.yaml', 'w') do |f|
    f.puts parser.dump.to_yaml
end
