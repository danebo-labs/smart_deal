# frozen_string_literal: true

require "stringio"

module FieldCases
  # Letter for the building administrator. The logo is Danebo's.
  # The price table of the sample letter is omitted: a case has no amount.
  class TechnicalReportPdf
    LOGO = Rails.root.join("app/assets/images/logo_mobile.png")

    def self.render(document)
      new(document).render
    end

    def initialize(document)
      @document = document
    end

    def render
      composer = HexaPDF::Composer.new(skip_page_creation: true) do |pdf|
        pdf.page_style(:default, page_size: :Letter) do |canvas, style|
          style.frame = style.create_frame(canvas.context, 56)
          canvas.fill_color(0.35)
          canvas.font("Helvetica", size: 9)
          canvas.text(footer_host, at: [ 56, 32 ])
        end
        pdf.new_page
        pdf.image(LOGO.to_s, width: 56) if LOGO.file?
        pdf.text("DANEBO VERTICAL - INFORME TECNICO", font: [ "Helvetica", { variant: :bold } ], font_size: 16, margin: [ 8, 0, 2, 0 ])
        pdf.text("Ref. #{@document[:reference]}", font_size: 11)
        pdf.text(@document[:date], font_size: 11, margin: [ 0, 0, 12, 0 ])
        pdf.text("Señores", font_size: 11)
        pdf.text("Administración", font: [ "Helvetica", { variant: :bold } ], font_size: 11)
        pdf.text("Presente", font_size: 11, margin: [ 0, 0, 10, 0 ])
        pdf.text(intro, font_size: 11, margin: [ 0, 0, 8, 0 ])
        heading(pdf, "Asunto")
        pdf.text(@document[:subject], font_size: 11, margin: [ 0, 0, 8, 0 ])
        heading(pdf, "Equipo")
        equipment(pdf)
        heading(pdf, "Consulta, diagnóstico y solución")
        analyses(pdf)
        pdf.text(
          "Este informe entrega a la administración lo que el técnico consultó y el análisis que Danebo publicó en el caso.",
          font_size: 10, fill_color: "444444", margin: [ 14, 0, 0, 0 ]
        )
      end
      io = StringIO.new
      composer.write(io)
      io.string
    end

    private

    def footer_host
      @document[:host].to_s.strip.presence || "danebo.ai"
    end

    def intro
      who = @document[:technician].present? ? " La atención quedó registrada por #{@document[:technician]}." : ""
      account = @document[:account].present? ? " Cuenta: #{@document[:account]}." : ""
      "Se entrega el informe técnico de la atención hecha con Danebo.#{who}#{account}"
    end

    def heading(pdf, title)
      pdf.text(title, font: [ "Helvetica", { variant: :bold } ], font_size: 12, margin: [ 8, 0, 4, 0 ])
    end

    def equipment(pdf)
      lines = @document[:equipment] + @document[:references].map { |value| "Referencia indicada: #{value}" }
      if lines.empty?
        pdf.text("La identidad del equipo no quedó confirmada en el caso.", font_size: 11)
      else
        lines.each { |line| pdf.text(line, font_size: 11) }
      end
    end

    def analyses(pdf)
      turns = @document[:turns]
      if turns.empty?
        pdf.text("Este caso todavía no tiene un análisis publicado.", font_size: 11)
        return
      end

      turns.each do |turn|
        pdf.text("Consulta #{turn[:sequence]}", font: [ "Helvetica", { variant: :bold } ], font_size: 11, margin: [ 8, 0, 2, 0 ])
        pdf.text(turn[:consultation], font_size: 11)
        draw_photo(pdf, turn[:photo])
        pdf.text("Análisis", font: [ "Helvetica", { variant: :bold } ], font_size: 11, margin: [ 4, 0, 2, 0 ])
        pdf.text(turn[:analysis], font_size: 11)
      end
    end

    def draw_photo(pdf, photo)
      return unless photo

      pdf.image(StringIO.new(photo[:bytes].b), width: 220, margin: [ 4, 0, 2, 0 ])
      pdf.text("Foto enviada con esta consulta.", font_size: 9, fill_color: "444444")
    rescue StandardError
      nil
    end
  end
end
